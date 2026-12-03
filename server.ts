import 'dotenv/config';
import express, { type Request, type Response } from 'express';
import fs from 'node:fs';
import http from 'node:http';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import crypto from 'node:crypto';
import { GoogleGenAI, ThinkingLevel, Type } from '@google/genai';
import { applicationDefault, getApps, initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import firebaseConfig from './firebase-applet-config.json' with { type: 'json' };
import { DEFAULT_WEB_ADMIN_EMAIL } from './src/ecs/initialData';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const PORT = Number(process.env.PORT) || 3000;
const IS_PRODUCTION = process.env.NODE_ENV === 'production';
const GEMINI_MODEL = process.env.GEMINI_MODEL?.trim() || 'gemini-4-hydrogen';

// --- AI briefing guard rails -------------------------------------------------
const MAX_SNAPSHOT_BYTES = 400_000;
const RATE_LIMIT_MAX = 5; // requests per window, per admin uid
const RATE_LIMIT_WINDOW_MS = 10 * 60 * 1000;
const CACHE_TTL_MS = 15 * 60 * 1000;

const rateBuckets = new Map<string, number[]>();
const briefingCache = new Map<string, { expires: number; body: unknown }>();

function allowRequest(uid: string): boolean {
  const now = Date.now();
  const recent = (rateBuckets.get(uid) ?? []).filter(
    (t) => now - t < RATE_LIMIT_WINDOW_MS
  );
  if (recent.length >= RATE_LIMIT_MAX) {
    rateBuckets.set(uid, recent);
    return false;
  }
  recent.push(now);
  rateBuckets.set(uid, recent);
  return true;
}

function ensureFirebaseAdmin() {
  if (getApps().length === 0) {
    initializeApp({
      projectId: firebaseConfig.projectId,
      credential: applicationDefault(),
    });
  }
}

/**
 * Verifies the Firebase ID token in the Authorization header and returns the
 * caller's uid only if they are a school administrator. The role is read from
 * the server-side `users/{uid}` document, never from the request body.
 */
async function requireAdmin(req: Request): Promise<{ uid: string } | { error: string; status: number }> {
  const header = req.headers.authorization ?? '';
  const match = /^Bearer (.+)$/i.exec(header);
  if (!match) {
    return { error: 'Sign in as an administrator to use AI briefings.', status: 401 };
  }
  try {
    ensureFirebaseAdmin();
    const decoded = await getAuth().verifyIdToken(match[1]);

    const email = (decoded.email ?? '').toLowerCase();
    if (decoded.email_verified === true && email === DEFAULT_WEB_ADMIN_EMAIL) {
      return { uid: decoded.uid };
    }

    const dbId = firebaseConfig.firestoreDatabaseId || '(default)';
    const snap = await getFirestore(dbId === '(default)' ? undefined : dbId)
      .doc(`users/${decoded.uid}`)
      .get();
    if (snap.exists && snap.data()?.role === 'admin') {
      return { uid: decoded.uid };
    }
    return { error: 'Admin AI briefings are restricted to the Admin Side portal.', status: 403 };
  } catch (err) {
    console.warn('AI briefing auth failed:', err instanceof Error ? err.message : err);
    return { error: 'Your session could not be verified. Please sign in again.', status: 401 };
  }
}

const SUMMARY_RESPONSE_SCHEMA = {
  type: Type.OBJECT,
  properties: {
    executiveOverview: {
      type: Type.STRING,
      description:
        'A crisp 2-3 sentence executive summary of overall school health, operational momentum, and key priorities.',
    },
    urgentAlerts: {
      type: Type.ARRAY,
      items: {
        type: Type.OBJECT,
        properties: {
          severity: {
            type: Type.STRING,
            description: 'One of: high, medium, low',
          },
          area: {
            type: Type.STRING,
            description: 'Module or operational area (e.g. Attendance, Assessments, Diary, Timetable).',
          },
          summary: {
            type: Type.STRING,
            description: 'Concise description of the issue or pending item.',
          },
          recommendedAction: {
            type: Type.STRING,
            description: 'Specific next step for the school administrator.',
          },
        },
        required: ['severity', 'area', 'summary', 'recommendedAction'],
      },
    },
    positiveHighlights: {
      type: Type.ARRAY,
      items: {
        type: Type.OBJECT,
        properties: {
          area: {
            type: Type.STRING,
            description: 'Area performing well (e.g. Curriculum, Mastery, Events, Attendance).',
          },
          comment: {
            type: Type.STRING,
            description: 'Brief encouraging commentary on well-going events, classes, or workflows.',
          },
        },
        required: ['area', 'comment'],
      },
    },
    workflowStatuses: {
      type: Type.ARRAY,
      items: {
        type: Type.OBJECT,
        properties: {
          workflow: {
            type: Type.STRING,
            description: 'Name of the school workflow.',
          },
          status: {
            type: Type.STRING,
            description: 'One of: smooth, attention, blocked',
          },
          summary: {
            type: Type.STRING,
            description: 'One-sentence commentary on workflow execution.',
          },
        },
        required: ['workflow', 'status', 'summary'],
      },
    },
  },
  required: [
    'executiveOverview',
    'urgentAlerts',
    'positiveHighlights',
    'workflowStatuses',
  ],
};

function createGeminiClient(): GoogleGenAI | null {
  const rawKey = process.env.GEMINI_API_KEY?.trim();
  if (!rawKey || rawKey === 'MY_GEMINI_API_KEY') {
    return null;
  }
  return new GoogleGenAI({
    apiKey: rawKey,
    httpOptions: {
      headers: {
        'User-Agent': 'aistudio-build',
      },
    },
  });
}

async function startServer() {
  const app = express();
  app.use(express.json({ limit: '1mb' }));

  app.get('/api/health', (_req: Request, res: Response) => {
    res.json({ ok: true, model: GEMINI_MODEL });
  });

  app.post('/api/admin/ai-summary', async (req: Request, res: Response) => {
    try {
      const caller = await requireAdmin(req);
      if ('error' in caller) {
        res.status(caller.status).json({ error: caller.error });
        return;
      }
      const { snapshot } = req.body ?? {};
      if (!snapshot || typeof snapshot !== 'object') {
        res.status(400).json({
          error: 'A valid school operational snapshot is required.',
        });
        return;
      }
      const snapshotJson = JSON.stringify(snapshot);
      if (snapshotJson.length > MAX_SNAPSHOT_BYTES) {
        res.status(413).json({ error: 'Snapshot is too large to summarise.' });
        return;
      }

      const cacheKey = crypto.createHash('sha256').update(snapshotJson).digest('hex');
      const cached = briefingCache.get(cacheKey);
      if (cached && cached.expires > Date.now()) {
        res.json(cached.body);
        return;
      }
      if (!allowRequest(caller.uid)) {
        res.status(429).json({
          error: 'Too many briefing requests. Please wait a few minutes and try again.',
        });
        return;
      }

      const ai = createGeminiClient();
      if (!ai) {
        res.status(503).json({
          error:
            'GEMINI_API_KEY is not configured yet. Add it in Settings > Secrets to enable live AI briefings.',
        });
        return;
      }

      const prompt = [
        'Analyze this live ScholaECS school snapshot for the School Administrator.',
        'Provide:',
        '1. An executive overview (2-3 sentences).',
        '2. Urgent alerts for learners in alertsContext.earlyWarningLearners (computed by deterministic rules; explain them, do not recompute), pending parent diary acknowledgments, learners scoring Approaching/Developing, attendance late/absent/uniform flags, unscheduled lesson plans, or upcoming exams.',
        '3. Positive highlights commenting on well-going events, high-mastery learners, smooth workflows, and strong curriculum progress.',
        '4. Workflow status summaries across Curriculum, Timetable, Class Register, School Diary, Assessment Books, and Calendar Events.',
        '',
        'School Snapshot JSON:',
        snapshotJson,
      ].join('\n');

      const runGeneration = () =>
        ai.models.generateContent({
          model: GEMINI_MODEL,
          contents: prompt,
          config: {
            systemInstruction:
              'You are an expert K-12 school operations analyst assisting a school principal/administrator. Be concrete, cite actual learner/teacher/event names and numbers from the provided JSON snapshot, keep commentary concise and constructive, and never invent data not present in the snapshot. Learner names are pseudonymised as Learner-NNN; use those labels exactly as given.',
            responseMimeType: 'application/json',
            responseSchema: SUMMARY_RESPONSE_SCHEMA,
            thinkingConfig: { thinkingLevel: ThinkingLevel.LOW },
          },
        });

      let response;
      try {
        response = await runGeneration();
      } catch (firstErr: unknown) {
        const firstStatus = (firstErr as { status?: number })?.status;
        const firstMsg =
          firstErr instanceof Error ? firstErr.message : String(firstErr);
        if (firstStatus === 503 || firstStatus === 429 || firstMsg.includes('"code":503')) {
          await new Promise((resolve) => setTimeout(resolve, 800));
          response = await runGeneration();
        } else {
          throw firstErr;
        }
      }

      const rawText = (response.text ?? '').trim();
      if (!rawText) {
        res.status(502).json({
          error: 'Gemini returned an empty summary response. Please try again.',
        });
        return;
      }

      const parsed = JSON.parse(rawText);
      const body = {
        model: GEMINI_MODEL,
        generatedAt: new Date().toISOString(),
        summary: parsed,
      };
      briefingCache.set(cacheKey, { expires: Date.now() + CACHE_TTL_MS, body });
      res.json(body);
    } catch (err: unknown) {
      let message =
        err instanceof Error ? err.message : 'Unexpected Gemini API error.';
      let status =
        typeof (err as { status?: unknown })?.status === 'number'
          ? (err as { status: number }).status
          : 500;

      if (message.trim().startsWith('{')) {
        try {
          const parsedErr = JSON.parse(message) as {
            error?: { message?: string; code?: number };
          };
          if (parsedErr.error?.message) {
            message = parsedErr.error.message;
          }
          if (typeof parsedErr.error?.code === 'number') {
            status = parsedErr.error.code;
          }
        } catch {
          // Keep original message if not valid JSON
        }
      }

      res.status(status >= 400 && status < 600 ? status : 500).json({
        error: message,
      });
    }
  });

  const httpServer = http.createServer(app);

  if (!IS_PRODUCTION) {
    const { createServer: createViteServer } = await import('vite');
    const vite = await createViteServer({
      server: {
        middlewareMode: true,
        ws: { server: httpServer },
        hmr: { server: httpServer },
      },
      appType: 'spa',
    });
    app.use(vite.middlewares);
  } else {
    const distDir = path.resolve(__dirname, 'dist');
    app.use(express.static(distDir));
    app.get('*', (_req: Request, res: Response) => {
      const indexFile = path.join(distDir, 'index.html');
      if (fs.existsSync(indexFile)) {
        res.sendFile(indexFile);
      } else {
        res.status(404).send('Build output not found. Run npm run build.');
      }
    });
  }

  httpServer.listen(PORT, '0.0.0.0', () => {
    console.log(`ScholaECS server listening on http://0.0.0.0:${PORT}`);
  });
}

startServer().catch((err) => {
  console.error('Failed to start server:', err);
  process.exit(1);
});
