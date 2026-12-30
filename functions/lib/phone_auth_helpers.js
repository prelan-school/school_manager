"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.PHONE_EMAIL_DOMAIN = void 0;
exports.phoneDigitsToSyntheticEmail = phoneDigitsToSyntheticEmail;
exports.phoneDigitsToInviteDocId = phoneDigitsToInviteDocId;
exports.isSyntheticPhoneEmail = isSyntheticPhoneEmail;
exports.validateNewPassword = validateNewPassword;
exports.PHONE_EMAIL_DOMAIN = "phone.school.invalid";
function phoneDigitsToSyntheticEmail(digits) {
    return `${digits}@${exports.PHONE_EMAIL_DOMAIN}`;
}
function phoneDigitsToInviteDocId(digits) {
    return `phone_${digits}`;
}
function isSyntheticPhoneEmail(email) {
    if (typeof email !== "string")
        return false;
    return email.trim().toLowerCase().endsWith(`@${exports.PHONE_EMAIL_DOMAIN}`);
}
function validateNewPassword(raw) {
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
//# sourceMappingURL=phone_auth_helpers.js.map