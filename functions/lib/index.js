"use strict";
var __createBinding = (this && this.__createBinding) || (Object.create ? (function(o, m, k, k2) {
    if (k2 === undefined) k2 = k;
    var desc = Object.getOwnPropertyDescriptor(m, k);
    if (!desc || ("get" in desc ? !m.__esModule : desc.writable || desc.configurable)) {
      desc = { enumerable: true, get: function() { return m[k]; } };
    }
    Object.defineProperty(o, k2, desc);
}) : (function(o, m, k, k2) {
    if (k2 === undefined) k2 = k;
    o[k2] = m[k];
}));
var __setModuleDefault = (this && this.__setModuleDefault) || (Object.create ? (function(o, v) {
    Object.defineProperty(o, "default", { enumerable: true, value: v });
}) : function(o, v) {
    o["default"] = v;
});
var __importStar = (this && this.__importStar) || (function () {
    var ownKeys = function(o) {
        ownKeys = Object.getOwnPropertyNames || function (o) {
            var ar = [];
            for (var k in o) if (Object.prototype.hasOwnProperty.call(o, k)) ar[ar.length] = k;
            return ar;
        };
        return ownKeys(o);
    };
    return function (mod) {
        if (mod && mod.__esModule) return mod;
        var result = {};
        if (mod != null) for (var k = ownKeys(mod), i = 0; i < k.length; i++) if (k[i] !== "default") __createBinding(result, mod, k[i]);
        __setModuleDefault(result, mod);
        return result;
    };
})();
Object.defineProperty(exports, "__esModule", { value: true });
exports.completePhonePasswordAuth = exports.getParentAttendance = exports.retryDiaryWhatsApp = exports.onDiaryEntryCreatedSendWhatsApp = void 0;
const admin = __importStar(require("firebase-admin"));
const firestore_1 = require("firebase-functions/v2/firestore");
const https_1 = require("firebase-functions/v2/https");
const params_1 = require("firebase-functions/params");
const whatsapp_helpers_1 = require("./whatsapp_helpers");
const roll_call_helpers_1 = require("./roll_call_helpers");
const phone_auth_helpers_1 = require("./phone_auth_helpers");
admin.initializeApp();
const db = admin.firestore();
const whatsappAccessToken = (0, params_1.defineSecret)("WHATSAPP_ACCESS_TOKEN");
const whatsappPhoneNumberId = (0, params_1.defineSecret)("WHATSAPP_PHONE_NUMBER_ID");
const whatsappTemplateName = (0, params_1.defineString)("WHATSAPP_TEMPLATE_NAME", {
    default: "school_diary_update",
});
const whatsappTemplateLang = (0, params_1.defineString)("WHATSAPP_TEMPLATE_LANG", {
    default: "en",
});
const whatsappGraphVersion = (0, params_1.defineString)("WHATSAPP_GRAPH_VERSION", {
    default: "v27.0",
});
const whatsappAllowedOrigins = (0, params_1.defineString)("WHATSAPP_ALLOWED_ORIGINS", {
    default: "https://portal.prelanschools.com",
});
const whatsappEnabled = (0, params_1.defineString)("WHATSAPP_ENABLED", {
    default: "false",
});
function resolveAllowedOrigin(origin) {
    if (!origin)
        return null;
    try {
        const parsed = new URL(origin);
        const projectId = process.env.GCLOUD_PROJECT || process.env.GCP_PROJECT || "";
        const host = parsed.hostname.toLowerCase();
        const isDefaultHttpsPort = !parsed.port || parsed.port === "443";
        if ((parsed.protocol === "http:" || parsed.protocol === "https:") &&
            (host === "localhost" || host === "127.0.0.1")) {
            return origin;
        }
        if (parsed.protocol === "https:" &&
            isDefaultHttpsPort &&
            host === "portal.prelanschools.com") {
            return origin;
        }
        if (parsed.protocol === "https:" &&
            projectId &&
            (host === `${projectId}.web.app` || host === `${projectId}.firebaseapp.com`)) {
            return origin;
        }
        const extraOrigins = whatsappAllowedOrigins
            .value()
            .split(",")
            .map((s) => s.trim().replace(/\/+$/, ""))
            .filter(Boolean);
        if (extraOrigins.includes(parsed.origin) || extraOrigins.includes(origin)) {
            return origin;
        }
        console.warn("CORS origin rejected", {
            origin,
            configuredExtraOriginsCount: extraOrigins.length,
        });
    }
    catch {
        console.warn("CORS origin invalid URL", { origin });
        return null;
    }
    return null;
}
async function resolveDiaryContext(entry) {
    const learnerId = String(entry.learnerId ?? "").trim();
    const classroomId = String(entry.classroomId ?? "").trim();
    const subjectId = String(entry.subjectId ?? "").trim();
    const [learnerSnap, classroomSnap, subjectSnap, schoolProfileSnap] = await Promise.all([
        (0, whatsapp_helpers_1.isValidFirestoreId)(learnerId)
            ? db.collection("learners").doc(learnerId).get()
            : Promise.resolve(null),
        (0, whatsapp_helpers_1.isValidFirestoreId)(classroomId)
            ? db.collection("classrooms").doc(classroomId).get()
            : Promise.resolve(null),
        (0, whatsapp_helpers_1.isValidFirestoreId)(subjectId)
            ? db.collection("subjects").doc(subjectId).get()
            : Promise.resolve(null),
        db.collection("school_settings").doc("profile").get(),
    ]);
    const learner = learnerSnap?.exists ? learnerSnap.data() ?? {} : {};
    const classroom = classroomSnap?.exists ? classroomSnap.data() ?? {} : {};
    const subject = subjectSnap?.exists ? subjectSnap.data() ?? {} : {};
    const profile = schoolProfileSnap.exists ? schoolProfileSnap.data() ?? {} : {};
    const schoolName = typeof profile.schoolName === "string" && profile.schoolName.trim()
        ? profile.schoolName.trim()
        : "School Portal";
    const learnerName = typeof learner.name === "string" && learner.name.trim()
        ? learner.name.trim()
        : learnerId || "Learner";
    const classroomLabel = typeof classroom.name === "string" && classroom.name.trim()
        ? classroom.name.trim()
        : classroomId;
    const subjectLabel = typeof subject.name === "string" && subject.name.trim()
        ? subject.name.trim()
        : "General";
    return {
        learnerId,
        classroomId,
        guardianPhoneRaw: learner.guardianPhone ?? learner.parentPhone ?? "",
        diary: {
            schoolName,
            learnerName,
            classroomLabel,
            entryDate: String(entry.date ?? ""),
            subjectLabel,
            homeworkSummary: String(entry.homeworkSummary ?? ""),
            teacherNote: String(entry.teacherNote ?? ""),
            coreCompetency: typeof entry.coreCompetency === "string" ? entry.coreCompetency : null,
            coreValue: typeof entry.coreValue === "string" ? entry.coreValue : null,
            pciFocus: typeof entry.pciFocus === "string" ? entry.pciFocus : null,
            cslActivity: typeof entry.cslActivity === "string" ? entry.cslActivity : null,
        },
    };
}
function maskIdentifier(value) {
    const cleaned = value.trim();
    if (!cleaned)
        return "(empty)";
    if (cleaned.length <= 6)
        return `len=${cleaned.length}`;
    return `len=${cleaned.length} ${cleaned.slice(0, 4)}...${cleaned.slice(-3)}`;
}
function sanitizeMetaError(rawBody, httpStatus, context) {
    const phoneIdHint = context ? maskIdentifier(context.phoneNumberId) : null;
    const safeContext = context
        ? {
            entryId: context.entryId,
            graphVersion: context.graphVersion,
            phoneNumberIdHint: phoneIdHint,
            templateName: context.templateName,
            languageCode: context.languageCode,
        }
        : null;
    let errType = "";
    let errCode = null;
    let errSubcode = null;
    let errMessage = "";
    let errDetails = "";
    let fbtraceId = "";
    let isTransient = null;
    if (rawBody && typeof rawBody === "object") {
        const err = rawBody.error;
        if (err && typeof err === "object") {
            if (typeof err.type === "string")
                errType = err.type.trim();
            if (typeof err.code === "number" || typeof err.code === "string") {
                errCode = err.code;
            }
            if (typeof err.error_subcode === "number" ||
                typeof err.error_subcode === "string") {
                errSubcode = err.error_subcode;
            }
            if (typeof err.message === "string")
                errMessage = err.message.trim();
            if (err.error_data &&
                typeof err.error_data === "object" &&
                typeof err.error_data.details === "string") {
                errDetails = err.error_data.details.trim();
            }
            else if (typeof err.error_user_msg === "string") {
                errDetails = err.error_user_msg.trim();
            }
            if (typeof err.fbtrace_id === "string")
                fbtraceId = err.fbtrace_id.trim();
            if (typeof err.is_transient === "boolean")
                isTransient = err.is_transient;
        }
    }
    console.error("Meta WhatsApp API error", {
        httpStatus,
        type: errType || null,
        code: errCode,
        subcode: errSubcode,
        message: errMessage || null,
        details: errDetails || null,
        fbtraceId: fbtraceId || null,
        isTransient,
        context: safeContext,
        rawError: rawBody && typeof rawBody === "object"
            ? rawBody.error ?? rawBody
            : typeof rawBody === "string"
                ? rawBody.slice(0, 300)
                : null,
    });
    const parts = [`HTTP ${httpStatus}`];
    if (errCode !== null) {
        parts.push(errSubcode !== null ? `code ${errCode}/${errSubcode}` : `code ${errCode}`);
    }
    if (errType)
        parts.push(errType);
    if (errMessage)
        parts.push(errMessage.slice(0, 180));
    if (errDetails && errDetails !== errMessage) {
        parts.push(`details: ${errDetails.slice(0, 120)}`);
    }
    if (fbtraceId)
        parts.push(`trace: ${fbtraceId}`);
    if (context) {
        parts.push(`tpl: ${context.templateName}/${context.languageCode} (${context.graphVersion}, phoneId ${phoneIdHint})`);
    }
    const combined = parts.join(" | ");
    return combined.length > 420 ? `${combined.slice(0, 417)}...` : combined;
}
async function sendDiaryEntryWhatsApp(entryId, entry, options) {
    if (whatsappEnabled.value().trim().toLowerCase() !== "true") {
        return {
            status: "skipped",
            maskedPhone: null,
            messageId: null,
            errorMessage: "WhatsApp notifications are currently turned off.",
        };
    }
    const logRef = db.collection("diary_whatsapp_logs").doc(entryId);
    const learnerId = String(entry.learnerId ?? "").trim();
    const classroomId = String(entry.classroomId ?? "").trim();
    // Atomically acquire pending lock to prevent duplicate sends.
    const acquired = await db.runTransaction(async (tx) => {
        const logSnap = await tx.get(logRef);
        const existing = logSnap.exists ? logSnap.data() ?? {} : {};
        const prevStatus = existing.status;
        const prevAttempts = typeof existing.attempts === "number" ? existing.attempts : 0;
        if (prevStatus === "sent") {
            return false;
        }
        if (prevStatus === "pending") {
            const updatedAt = existing.updatedAt;
            const updatedMs = updatedAt && typeof updatedAt.toMillis === "function"
                ? updatedAt.toMillis()
                : 0;
            const isStale = Date.now() - updatedMs > 2 * 60 * 1000;
            if (!options.allowRetry || !isStale) {
                return false;
            }
        }
        if (!options.allowRetry && (prevStatus === "failed" || prevStatus === "skipped")) {
            return false;
        }
        tx.set(logRef, {
            entryId,
            learnerId,
            classroomId,
            status: "pending",
            maskedPhone: existing.maskedPhone ?? null,
            messageId: existing.messageId ?? null,
            attempts: prevAttempts + 1,
            errorMessage: null,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        return true;
    });
    if (!acquired) {
        const currentSnap = await logRef.get();
        const cur = currentSnap.data() ?? {};
        return {
            status: cur.status ?? "sent",
            maskedPhone: cur.maskedPhone ?? null,
            messageId: cur.messageId ?? null,
            errorMessage: cur.errorMessage ?? null,
        };
    }
    try {
        const ctx = await resolveDiaryContext(entry);
        const normalizedPhone = (0, whatsapp_helpers_1.normalizeKenyaWhatsAppNumber)(ctx.guardianPhoneRaw);
        const maskedPhone = (0, whatsapp_helpers_1.maskPhoneNumber)(normalizedPhone);
        if (!normalizedPhone) {
            const msg = "Missing or invalid guardian phone number.";
            await logRef.set({
                status: "skipped",
                maskedPhone: null,
                errorMessage: msg,
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            }, { merge: true });
            return { status: "skipped", maskedPhone: null, messageId: null, errorMessage: msg };
        }
        const token = whatsappAccessToken.value().trim();
        const phoneNumberId = whatsappPhoneNumberId.value().trim();
        if (!token || !phoneNumberId) {
            const msg = "WhatsApp credentials are not configured yet on the server (WHATSAPP_ACCESS_TOKEN / WHATSAPP_PHONE_NUMBER_ID).";
            await logRef.set({
                status: "failed",
                maskedPhone,
                errorMessage: msg,
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            }, { merge: true });
            return { status: "failed", maskedPhone, messageId: null, errorMessage: msg };
        }
        const graphVersion = whatsappGraphVersion.value().trim() || "v27.0";
        const templateName = whatsappTemplateName.value().trim() || "school_diary_update";
        const languageCode = whatsappTemplateLang.value().trim() || "en";
        const payload = (0, whatsapp_helpers_1.buildDiaryTemplatePayload)({
            to: normalizedPhone,
            templateName,
            languageCode,
            diary: ctx.diary,
        });
        const endpoint = `https://graph.facebook.com/${encodeURIComponent(graphVersion)}/${encodeURIComponent(phoneNumberId)}/messages`;
        const response = await fetch(endpoint, {
            method: "POST",
            headers: {
                Authorization: `Bearer ${token}`,
                "Content-Type": "application/json",
            },
            body: JSON.stringify(payload),
        });
        const responseJson = await response.json().catch(() => null);
        if (!response.ok) {
            const errMsg = sanitizeMetaError(responseJson, response.status, {
                entryId,
                graphVersion,
                phoneNumberId,
                templateName,
                languageCode,
            });
            await logRef.set({
                status: "failed",
                maskedPhone,
                errorMessage: errMsg,
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            }, { merge: true });
            return { status: "failed", maskedPhone, messageId: null, errorMessage: errMsg };
        }
        const messageId = responseJson &&
            typeof responseJson === "object" &&
            Array.isArray(responseJson.messages)
            ? String((responseJson.messages[0]?.id) ??
                "").trim() || null
            : null;
        await logRef.set({
            status: "sent",
            maskedPhone,
            messageId,
            errorMessage: null,
            sentAt: admin.firestore.FieldValue.serverTimestamp(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        return { status: "sent", maskedPhone, messageId, errorMessage: null };
    }
    catch (err) {
        const msg = err instanceof Error ? err.message.slice(0, 220) : "Unexpected WhatsApp send failure.";
        await logRef.set({
            status: "failed",
            errorMessage: msg,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        return { status: "failed", maskedPhone: null, messageId: null, errorMessage: msg };
    }
}
/**
 * Automatically sends a WhatsApp template message whenever a new diary entry
 * document is created (covers both single-learner saves and class broadcasts).
 */
exports.onDiaryEntryCreatedSendWhatsApp = (0, firestore_1.onDocumentCreated)({
    document: "diary_entries/{entryId}",
    region: "us-central1",
    secrets: [whatsappAccessToken, whatsappPhoneNumberId],
    retry: false,
}, async (event) => {
    const snap = event.data;
    if (!snap)
        return;
    const entryId = event.params.entryId;
    if (!(0, whatsapp_helpers_1.isValidFirestoreId)(entryId))
        return;
    const data = snap.data();
    if (!data)
        return;
    await sendDiaryEntryWhatsApp(entryId, data, { allowRetry: false });
});
/**
 * Authenticated endpoint allowing admins (or the assigned homeroom teacher)
 * to retry a failed or skipped WhatsApp diary notification.
 */
exports.retryDiaryWhatsApp = (0, https_1.onRequest)({
    region: "us-central1",
    secrets: [whatsappAccessToken, whatsappPhoneNumberId],
}, async (req, res) => {
    const allowedOrigin = resolveAllowedOrigin(req.headers.origin);
    if (allowedOrigin) {
        res.set("Access-Control-Allow-Origin", allowedOrigin);
        res.set("Vary", "Origin");
        res.set("Access-Control-Allow-Methods", "POST, OPTIONS");
        res.set("Access-Control-Allow-Headers", "Authorization, Content-Type");
    }
    if (req.method === "OPTIONS") {
        res.status(allowedOrigin ? 204 : 403).send("");
        return;
    }
    if (req.method !== "POST") {
        res.status(405).json({ error: "Method not allowed." });
        return;
    }
    const authHeader = String(req.headers.authorization ?? "");
    if (!authHeader.startsWith("Bearer ")) {
        res.status(401).json({ error: "Missing sign-in token." });
        return;
    }
    const idToken = authHeader.slice("Bearer ".length).trim();
    if (!idToken) {
        res.status(401).json({ error: "Missing sign-in token." });
        return;
    }
    let decoded;
    try {
        decoded = await admin.auth().verifyIdToken(idToken);
    }
    catch {
        res.status(401).json({ error: "Invalid or expired sign-in token." });
        return;
    }
    const email = typeof decoded.email === "string" ? decoded.email.toLowerCase() : "";
    const isBootstrappedAdmin = decoded.email_verified === true && email === "prelanadm@gmail.com";
    const userSnap = await db.collection("users").doc(decoded.uid).get();
    const userData = userSnap.exists ? userSnap.data() ?? {} : {};
    const role = String(userData.role ?? "").trim();
    const isAdmin = isBootstrappedAdmin || role === "admin";
    const isTeacher = role === "teacher";
    if (!isAdmin && !isTeacher) {
        res.status(403).json({ error: "Only school staff can retry WhatsApp messages." });
        return;
    }
    const body = (req.body && typeof req.body === "object" ? req.body : {});
    const entryId = body.entryId;
    if (!(0, whatsapp_helpers_1.isValidFirestoreId)(entryId)) {
        res.status(400).json({ error: "Invalid diary entry ID." });
        return;
    }
    const entrySnap = await db.collection("diary_entries").doc(entryId).get();
    if (!entrySnap.exists) {
        res.status(404).json({ error: "Diary entry not found." });
        return;
    }
    const entryData = entrySnap.data() ?? {};
    if (isTeacher && !isAdmin) {
        const teacherId = String(userData.teacherId ?? "").trim();
        const classroomId = String(entryData.classroomId ?? "").trim();
        if (!teacherId || !(0, whatsapp_helpers_1.isValidFirestoreId)(classroomId)) {
            res.status(403).json({ error: "You are not assigned to this class." });
            return;
        }
        const clsSnap = await db.collection("classrooms").doc(classroomId).get();
        const clsData = clsSnap.exists ? clsSnap.data() ?? {} : {};
        const isHomeroom = String(clsData.classTeacherId ?? "").trim() === teacherId;
        if (!isHomeroom) {
            res.status(403).json({ error: "Only the homeroom teacher or admin can retry this entry." });
            return;
        }
    }
    const result = await sendDiaryEntryWhatsApp(entryId, entryData, {
        allowRetry: true,
    });
    res.status(200).json(result);
});
/**
 * Authenticated endpoint for verified parents to fetch attendance ONLY for
 * their own linked learners from compact class-level `roll_calls` documents.
 */
exports.getParentAttendance = (0, https_1.onRequest)({
    region: "us-central1",
}, async (req, res) => {
    const allowedOrigin = resolveAllowedOrigin(req.headers.origin);
    if (allowedOrigin) {
        res.set("Access-Control-Allow-Origin", allowedOrigin);
        res.set("Vary", "Origin");
        res.set("Access-Control-Allow-Methods", "POST, OPTIONS");
        res.set("Access-Control-Allow-Headers", "Authorization, Content-Type");
    }
    if (req.method === "OPTIONS") {
        res.status(allowedOrigin ? 204 : 403).send("");
        return;
    }
    if (req.method !== "POST") {
        res.status(405).json({ error: "Method not allowed." });
        return;
    }
    const authHeader = String(req.headers.authorization ?? "");
    if (!authHeader.startsWith("Bearer ")) {
        res.status(401).json({ error: "Missing sign-in token." });
        return;
    }
    const idToken = authHeader.slice("Bearer ".length).trim();
    if (!idToken) {
        res.status(401).json({ error: "Missing sign-in token." });
        return;
    }
    let decoded;
    try {
        decoded = await admin.auth().verifyIdToken(idToken);
    }
    catch {
        res.status(401).json({ error: "Invalid or expired sign-in token." });
        return;
    }
    if (decoded.email_verified !== true) {
        res.status(403).json({ error: "Verified email required to view child attendance." });
        return;
    }
    const userSnap = await db.collection("users").doc(decoded.uid).get();
    const userData = userSnap.exists ? userSnap.data() ?? {} : {};
    const role = String(userData.role ?? "").trim();
    if (role !== "parent") {
        res.status(403).json({ error: "Only parent accounts can call this endpoint." });
        return;
    }
    const linkedRaw = Array.isArray(userData.linkedLearnerIds)
        ? userData.linkedLearnerIds
        : [];
    const allowedLearnerIds = new Set(linkedRaw
        .map((id) => String(id ?? "").trim())
        .filter((id) => (0, whatsapp_helpers_1.isValidFirestoreId)(id)));
    if (allowedLearnerIds.size === 0) {
        res.status(200).json({ records: [] });
        return;
    }
    const body = (req.body && typeof req.body === "object" ? req.body : {});
    const defaultSince = new Date(Date.now() - 90 * 24 * 60 * 60 * 1000)
        .toISOString()
        .slice(0, 10);
    const sinceDate = (0, roll_call_helpers_1.isValidIsoDate)(body.sinceDate)
        ? body.sinceDate.trim()
        : defaultSince;
    const learnerIdList = Array.from(allowedLearnerIds);
    const classroomIds = new Set();
    for (let i = 0; i < learnerIdList.length; i += 10) {
        const chunk = learnerIdList.slice(i, i + 10);
        const snap = await db
            .collection("learners")
            .where(admin.firestore.FieldPath.documentId(), "in", chunk)
            .get();
        for (const doc of snap.docs) {
            const clsId = String(doc.data().classroomId ?? "").trim();
            if ((0, whatsapp_helpers_1.isValidFirestoreId)(clsId)) {
                classroomIds.add(clsId);
            }
        }
    }
    if (classroomIds.size === 0) {
        res.status(200).json({ records: [] });
        return;
    }
    const clsList = Array.from(classroomIds);
    const rollCalls = [];
    for (let i = 0; i < clsList.length; i += 10) {
        const chunk = clsList.slice(i, i + 10);
        const snap = await db
            .collection("roll_calls")
            .where("classroomId", "in", chunk)
            .where("date", ">=", sinceDate)
            .get();
        for (const doc of snap.docs) {
            rollCalls.push({ id: doc.id, ...doc.data() });
        }
    }
    const records = (0, roll_call_helpers_1.extractParentRollCallEntries)({
        rollCalls,
        allowedLearnerIds,
        sinceDate,
    });
    res.status(200).json({ records });
});
const ALLOWED_PORTAL_ROLES = new Set(["admin", "teacher", "parent"]);
/**
 * Invite-only Phone + Password activation and password reset endpoint.
 * Requires a freshly verified Firebase Phone Auth ID token (SMS OTP proved
 * ownership of `decoded.phone_number`). Daily sign-ins use normal Email+Password
 * against the non-routable synthetic alias with zero SMS cost.
 */
exports.completePhonePasswordAuth = (0, https_1.onRequest)({
    region: "us-central1",
}, async (req, res) => {
    const allowedOrigin = resolveAllowedOrigin(req.headers.origin);
    if (allowedOrigin) {
        res.set("Access-Control-Allow-Origin", allowedOrigin);
        res.set("Vary", "Origin");
        res.set("Access-Control-Allow-Methods", "POST, OPTIONS");
        res.set("Access-Control-Allow-Headers", "Authorization, Content-Type");
    }
    if (req.method === "OPTIONS") {
        res.status(allowedOrigin ? 204 : 403).send("");
        return;
    }
    if (req.method !== "POST") {
        res.status(405).json({ error: "Method not allowed." });
        return;
    }
    const authHeader = String(req.headers.authorization ?? "");
    if (!authHeader.startsWith("Bearer ")) {
        res.status(401).json({ error: "Missing phone verification token." });
        return;
    }
    const idToken = authHeader.slice("Bearer ".length).trim();
    if (!idToken) {
        res.status(401).json({ error: "Missing phone verification token." });
        return;
    }
    let decoded;
    try {
        decoded = await admin.auth().verifyIdToken(idToken);
    }
    catch {
        res.status(401).json({ error: "Invalid or expired phone verification token." });
        return;
    }
    const verifiedPhoneRaw = decoded.phone_number;
    const digits = (0, whatsapp_helpers_1.normalizeKenyaWhatsAppNumber)(verifiedPhoneRaw);
    if (!digits) {
        res.status(403).json({
            error: "A valid SMS-verified phone number is required.",
        });
        return;
    }
    const body = (req.body && typeof req.body === "object" ? req.body : {});
    const passwordError = (0, phone_auth_helpers_1.validateNewPassword)(body.password);
    if (passwordError) {
        res.status(400).json({ error: passwordError });
        return;
    }
    const password = String(body.password);
    const e164Phone = `+${digits}`;
    const syntheticEmail = (0, phone_auth_helpers_1.phoneDigitsToSyntheticEmail)(digits);
    const inviteDocId = (0, phone_auth_helpers_1.phoneDigitsToInviteDocId)(digits);
    const cleanupTempPhoneUser = async (targetUid) => {
        if (decoded.uid !== targetUid && !decoded.email) {
            await admin.auth().deleteUser(decoded.uid).catch(() => undefined);
        }
    };
    try {
        let existingUser = null;
        try {
            existingUser = await admin.auth().getUserByEmail(syntheticEmail);
        }
        catch (err) {
            const code = err.code;
            if (code !== "auth/user-not-found") {
                throw err;
            }
        }
        if (existingUser) {
            await admin.auth().updateUser(existingUser.uid, {
                password,
                emailVerified: true,
            });
            await cleanupTempPhoneUser(existingUser.uid);
            res.status(200).json({
                status: "password_updated",
                email: syntheticEmail,
                phoneNumber: e164Phone,
            });
            return;
        }
        // First-time activation is strictly invite-only.
        const inviteRef = db.collection("user_invites").doc(inviteDocId);
        const inviteSnap = await inviteRef.get();
        if (!inviteSnap.exists) {
            await cleanupTempPhoneUser("");
            res.status(403).json({
                error: "This phone number has not been invited yet. Ask your school administrator to register it first.",
            });
            return;
        }
        const invite = inviteSnap.data() ?? {};
        const role = String(invite.role ?? "").trim();
        if (!ALLOWED_PORTAL_ROLES.has(role)) {
            await cleanupTempPhoneUser("");
            res.status(403).json({ error: "Invalid invite role configuration." });
            return;
        }
        const displayName = typeof invite.displayName === "string" && invite.displayName.trim()
            ? invite.displayName.trim().slice(0, 120)
            : e164Phone;
        const teacherId = role === "parent"
            ? null
            : typeof invite.teacherId === "string" && invite.teacherId.trim()
                ? invite.teacherId.trim()
                : null;
        const linkedLearnerIds = role === "parent" && Array.isArray(invite.linkedLearnerIds)
            ? invite.linkedLearnerIds
                .map((id) => String(id ?? "").trim())
                .filter((id) => (0, whatsapp_helpers_1.isValidFirestoreId)(id))
                .slice(0, 25)
            : [];
        const created = await admin.auth().createUser({
            email: syntheticEmail,
            emailVerified: true,
            password,
            displayName,
        });
        await db.collection("users").doc(created.uid).set({
            uid: created.uid,
            email: syntheticEmail,
            phoneNumber: e164Phone,
            displayName,
            role,
            teacherId,
            linkedLearnerIds,
            inviteStatus: "active",
            invitedBy: typeof invite.invitedBy === "string" && invite.invitedBy.trim()
                ? invite.invitedBy.trim()
                : "School Administrator",
            createdAt: admin.firestore.FieldValue.serverTimestamp(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        await inviteRef.delete().catch(() => undefined);
        await cleanupTempPhoneUser(created.uid);
        res.status(200).json({
            status: "activated",
            email: syntheticEmail,
            phoneNumber: e164Phone,
        });
    }
    catch (err) {
        const msg = err instanceof Error ? err.message.slice(0, 200) : "Phone account setup failed.";
        res.status(500).json({ error: msg });
    }
});
//# sourceMappingURL=index.js.map