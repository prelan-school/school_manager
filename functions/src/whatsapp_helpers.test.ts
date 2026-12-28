import test from "node:test";
import assert from "node:assert/strict";
import {
  buildDiaryTemplatePayload,
  formatDiaryNoteAndTags,
  isValidFirestoreId,
  maskPhoneNumber,
  normalizeKenyaWhatsAppNumber,
  sanitizeTemplateParam,
} from "./whatsapp_helpers";

test("normalizeKenyaWhatsAppNumber normalizes Kenyan local and international formats", () => {
  assert.equal(normalizeKenyaWhatsAppNumber("0712 401 218"), "254712401218");
  assert.equal(normalizeKenyaWhatsAppNumber("0110-123-456"), "254110123456");
  assert.equal(normalizeKenyaWhatsAppNumber("712401218"), "254712401218");
  assert.equal(normalizeKenyaWhatsAppNumber("110123456"), "254110123456");
  assert.equal(normalizeKenyaWhatsAppNumber("+254 712 401 218"), "254712401218");
  assert.equal(normalizeKenyaWhatsAppNumber("00254712401218"), "254712401218");
  assert.equal(normalizeKenyaWhatsAppNumber("254712401218"), "254712401218");
});

test("normalizeKenyaWhatsAppNumber allows other valid E.164 numbers and rejects invalid values", () => {
  assert.equal(normalizeKenyaWhatsAppNumber("+44 7700 900077"), "447700900077");
  assert.equal(normalizeKenyaWhatsAppNumber(""), null);
  assert.equal(normalizeKenyaWhatsAppNumber(null), null);
  assert.equal(normalizeKenyaWhatsAppNumber("07123"), null);
  assert.equal(normalizeKenyaWhatsAppNumber("not-a-phone"), null);
  assert.equal(normalizeKenyaWhatsAppNumber("0201234567"), null);
});

test("maskPhoneNumber masks middle digits safely", () => {
  assert.equal(maskPhoneNumber("254712401218"), "+254 *** *** 218");
  assert.equal(maskPhoneNumber("447700900077"), "+447 *** *** 077");
  assert.equal(maskPhoneNumber("1234"), null);
  assert.equal(maskPhoneNumber(null), null);
});

test("sanitizeTemplateParam collapses newlines, tabs, and repeated spaces and caps length", () => {
  assert.equal(
    sanitizeTemplateParam("Read\n\tpage   10\r\n   today", "Fallback"),
    "Read page 10 today",
  );
  assert.equal(sanitizeTemplateParam("   \n\t  ", "None"), "None");
  const longText = "word ".repeat(100);
  const capped = sanitizeTemplateParam(longText, "None", 40);
  assert.ok(capped.length <= 40);
  assert.ok(capped.endsWith("..."));
});

test("formatDiaryNoteAndTags combines teacher note with CBE tags", () => {
  const combined = formatDiaryNoteAndTags({
    schoolName: "Sunrise Academy",
    learnerName: "Amani Otieno",
    classroomLabel: "Grade 4 East",
    entryDate: "2026-05-12",
    subjectLabel: "Mathematics",
    homeworkSummary: "Complete fractions exercise",
    teacherNote: "Bring\ncompass tomorrow",
    coreCompetency: "Critical Thinking",
    coreValue: "Responsibility",
    pciFocus: "Financial Literacy",
    cslActivity: "Count coins at home",
  });
  assert.equal(
    combined,
    "Bring compass tomorrow — Skill: Critical Thinking | Value: Responsibility | Topic: Financial Literacy | Home Activity: Count coins at home",
  );
});

test("buildDiaryTemplatePayload produces Meta Cloud API template body with 6 parameters", () => {
  const payload = buildDiaryTemplatePayload({
    to: "254712401218",
    templateName: "school_diary_update",
    languageCode: "en_US",
    diary: {
      schoolName: "Sunrise Academy",
      learnerName: "Amani Otieno",
      classroomLabel: "Grade 4 East",
      entryDate: "2026-05-12",
      subjectLabel: "Mathematics",
      homeworkSummary: "Exercise 4B questions 1 to 6",
      teacherNote: "Well focused in class",
    },
  });

  assert.equal(payload.messaging_product, "whatsapp");
  assert.equal(payload.to, "254712401218");
  assert.equal(payload.type, "template");
  const template = payload.template as {
    name: string;
    language: { code: string };
    components: Array<{ type: string; parameters: Array<{ type: string; text: string }> }>;
  };
  assert.equal(template.name, "school_diary_update");
  assert.equal(template.language.code, "en_US");
  assert.equal(template.components.length, 1);
  assert.equal(template.components[0].parameters.length, 6);
  assert.equal(template.components[0].parameters[0].text, "Sunrise Academy");
  assert.equal(template.components[0].parameters[1].text, "Amani Otieno (Grade 4 East)");
  assert.equal(template.components[0].parameters[2].text, "2026-05-12");
  assert.equal(template.components[0].parameters[3].text, "Mathematics");
  assert.equal(template.components[0].parameters[4].text, "Exercise 4B questions 1 to 6");
  assert.equal(template.components[0].parameters[5].text, "Well focused in class");
});

test("isValidFirestoreId validates document IDs strictly", () => {
  assert.equal(isValidFirestoreId("dry_1735000000_0"), true);
  assert.equal(isValidFirestoreId("abc-123"), true);
  assert.equal(isValidFirestoreId(""), false);
  assert.equal(isValidFirestoreId("../secret"), false);
  assert.equal(isValidFirestoreId("bad id"), false);
  assert.equal(isValidFirestoreId("a".repeat(129)), false);
});
