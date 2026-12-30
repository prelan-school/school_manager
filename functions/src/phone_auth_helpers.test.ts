import test from "node:test";
import assert from "node:assert/strict";
import {
  isSyntheticPhoneEmail,
  phoneDigitsToInviteDocId,
  phoneDigitsToSyntheticEmail,
  validateNewPassword,
} from "./phone_auth_helpers";

test("phoneDigitsToSyntheticEmail and phoneDigitsToInviteDocId format deterministically", () => {
  assert.equal(
    phoneDigitsToSyntheticEmail("254712401218"),
    "254712401218@phone.school.invalid",
  );
  assert.equal(phoneDigitsToInviteDocId("254712401218"), "phone_254712401218");
});

test("isSyntheticPhoneEmail detects reserved phone domain case-insensitively", () => {
  assert.equal(isSyntheticPhoneEmail("254712401218@phone.school.invalid"), true);
  assert.equal(isSyntheticPhoneEmail("254712401218@PHONE.SCHOOL.INVALID"), true);
  assert.equal(isSyntheticPhoneEmail("admin@school.edu"), false);
  assert.equal(isSyntheticPhoneEmail(null), false);
});

test("validateNewPassword enforces minimum 8 and maximum 128 chars", () => {
  assert.equal(validateNewPassword("short"), "Password must be at least 8 characters.");
  assert.equal(validateNewPassword(null), "Password must be at least 8 characters.");
  assert.equal(validateNewPassword("a".repeat(129)), "Password is too long (max 128 characters).");
  assert.equal(validateNewPassword("School#2026"), null);
});
