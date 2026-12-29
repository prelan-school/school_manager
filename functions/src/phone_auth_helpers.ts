export const PHONE_EMAIL_DOMAIN = "phone.school.invalid";

export function phoneDigitsToSyntheticEmail(digits: string): string {
  return `${digits}@${PHONE_EMAIL_DOMAIN}`;
}

export function phoneDigitsToInviteDocId(digits: string): string {
  return `phone_${digits}`;
}

export function isSyntheticPhoneEmail(email: unknown): boolean {
  if (typeof email !== "string") return false;
  return email.trim().toLowerCase().endsWith(`@${PHONE_EMAIL_DOMAIN}`);
}

export function validateNewPassword(raw: unknown): string | null {
  if (typeof raw !== "string") {
    return "Password must be at least 8 characters.";
  }
  const password = raw;
  if (password.length < 8) {
    return "Password must be at least 8 characters.";
  }
  if (password.length > 128) {
    return "Password is too long (max 128 characters).";
  }
  return null;
}
