import { expect, test } from '@playwright/test';

test('health endpoint responds', async ({ request }) => {
  const res = await request.get('/api/health');
  expect(res.ok()).toBeTruthy();
});

test('AI briefing endpoint rejects unauthenticated callers', async ({ request }) => {
  const res = await request.post('/api/admin/ai-summary', {
    data: { role: 'admin', snapshot: { counts: {} } }, // old spoofable shape
  });
  expect(res.status()).toBe(401);
});

test('AI briefing endpoint rejects a forged bearer token', async ({ request }) => {
  const res = await request.post('/api/admin/ai-summary', {
    headers: { Authorization: 'Bearer not-a-real-token' },
    data: { snapshot: { counts: {} } },
  });
  expect(res.status()).toBe(401);
});

test('app shell loads and shows the sign-in gate', async ({ page }) => {
  await page.goto('/');
  await expect(page).toHaveTitle(/Schola/i);
  await expect(page.getByText(/sign in|log in|welcome/i).first()).toBeVisible();
});
