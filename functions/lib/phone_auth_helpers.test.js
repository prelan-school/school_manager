"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
const node_test_1 = __importDefault(require("node:test"));
const strict_1 = __importDefault(require("node:assert/strict"));
const phone_auth_helpers_1 = require("./phone_auth_helpers");
(0, node_test_1.default)("phoneDigitsToSyntheticEmail and phoneDigitsToInviteDocId format deterministically", () => {
    strict_1.default.equal((0, phone_auth_helpers_1.phoneDigitsToSyntheticEmail)("254712401218"), "254712401218@phone.school.invalid");
    strict_1.default.equal((0, phone_auth_helpers_1.phoneDigitsToInviteDocId)("254712401218"), "phone_254712401218");
});
(0, node_test_1.default)("isSyntheticPhoneEmail detects reserved phone domain case-insensitively", () => {
    strict_1.default.equal((0, phone_auth_helpers_1.isSyntheticPhoneEmail)("254712401218@phone.school.invalid"), true);
    strict_1.default.equal((0, phone_auth_helpers_1.isSyntheticPhoneEmail)("254712401218@PHONE.SCHOOL.INVALID"), true);
    strict_1.default.equal((0, phone_auth_helpers_1.isSyntheticPhoneEmail)("admin@school.edu"), false);
    strict_1.default.equal((0, phone_auth_helpers_1.isSyntheticPhoneEmail)(null), false);
});
(0, node_test_1.default)("validateNewPassword enforces minimum 8 and maximum 128 chars", () => {
    strict_1.default.equal((0, phone_auth_helpers_1.validateNewPassword)("short"), "Password must be at least 8 characters.");
    strict_1.default.equal((0, phone_auth_helpers_1.validateNewPassword)(null), "Password must be at least 8 characters.");
    strict_1.default.equal((0, phone_auth_helpers_1.validateNewPassword)("a".repeat(129)), "Password is too long (max 128 characters).");
    strict_1.default.equal((0, phone_auth_helpers_1.validateNewPassword)("School#2026"), null);
});
//# sourceMappingURL=phone_auth_helpers.test.js.map