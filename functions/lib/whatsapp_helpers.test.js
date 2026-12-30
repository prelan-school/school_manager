"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
const node_test_1 = __importDefault(require("node:test"));
const strict_1 = __importDefault(require("node:assert/strict"));
const whatsapp_helpers_1 = require("./whatsapp_helpers");
(0, node_test_1.default)("normalizeKenyaWhatsAppNumber normalizes Kenyan local and international formats", () => {
    strict_1.default.equal((0, whatsapp_helpers_1.normalizeKenyaWhatsAppNumber)("0712 401 218"), "254712401218");
    strict_1.default.equal((0, whatsapp_helpers_1.normalizeKenyaWhatsAppNumber)("0110-123-456"), "254110123456");
    strict_1.default.equal((0, whatsapp_helpers_1.normalizeKenyaWhatsAppNumber)("712401218"), "254712401218");
    strict_1.default.equal((0, whatsapp_helpers_1.normalizeKenyaWhatsAppNumber)("110123456"), "254110123456");
    strict_1.default.equal((0, whatsapp_helpers_1.normalizeKenyaWhatsAppNumber)("+254 712 401 218"), "254712401218");
    strict_1.default.equal((0, whatsapp_helpers_1.normalizeKenyaWhatsAppNumber)("00254712401218"), "254712401218");
    strict_1.default.equal((0, whatsapp_helpers_1.normalizeKenyaWhatsAppNumber)("254712401218"), "254712401218");
});
(0, node_test_1.default)("normalizeKenyaWhatsAppNumber allows other valid E.164 numbers and rejects invalid values", () => {
    strict_1.default.equal((0, whatsapp_helpers_1.normalizeKenyaWhatsAppNumber)("+44 7700 900077"), "447700900077");
    strict_1.default.equal((0, whatsapp_helpers_1.normalizeKenyaWhatsAppNumber)(""), null);
    strict_1.default.equal((0, whatsapp_helpers_1.normalizeKenyaWhatsAppNumber)(null), null);
    strict_1.default.equal((0, whatsapp_helpers_1.normalizeKenyaWhatsAppNumber)("07123"), null);
    strict_1.default.equal((0, whatsapp_helpers_1.normalizeKenyaWhatsAppNumber)("not-a-phone"), null);
    strict_1.default.equal((0, whatsapp_helpers_1.normalizeKenyaWhatsAppNumber)("0201234567"), null);
});
(0, node_test_1.default)("maskPhoneNumber masks middle digits safely", () => {
    strict_1.default.equal((0, whatsapp_helpers_1.maskPhoneNumber)("254712401218"), "+254 *** *** 218");
    strict_1.default.equal((0, whatsapp_helpers_1.maskPhoneNumber)("447700900077"), "+447 *** *** 077");
    strict_1.default.equal((0, whatsapp_helpers_1.maskPhoneNumber)("1234"), null);
    strict_1.default.equal((0, whatsapp_helpers_1.maskPhoneNumber)(null), null);
});
(0, node_test_1.default)("sanitizeTemplateParam collapses newlines, tabs, and repeated spaces and caps length", () => {
    strict_1.default.equal((0, whatsapp_helpers_1.sanitizeTemplateParam)("Read\n\tpage   10\r\n   today", "Fallback"), "Read page 10 today");
    strict_1.default.equal((0, whatsapp_helpers_1.sanitizeTemplateParam)("   \n\t  ", "None"), "None");
    const longText = "word ".repeat(100);
    const capped = (0, whatsapp_helpers_1.sanitizeTemplateParam)(longText, "None", 40);
    strict_1.default.ok(capped.length <= 40);
    strict_1.default.ok(capped.endsWith("..."));
});
(0, node_test_1.default)("formatDiaryNoteAndTags combines teacher note with CBE tags", () => {
    const combined = (0, whatsapp_helpers_1.formatDiaryNoteAndTags)({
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
    strict_1.default.equal(combined, "Bring compass tomorrow — Skill: Critical Thinking | Value: Responsibility | Topic: Financial Literacy | Home Activity: Count coins at home");
});
(0, node_test_1.default)("buildDiaryTemplatePayload produces Meta Cloud API template body with 6 parameters", () => {
    const payload = (0, whatsapp_helpers_1.buildDiaryTemplatePayload)({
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
    strict_1.default.equal(payload.messaging_product, "whatsapp");
    strict_1.default.equal(payload.to, "254712401218");
    strict_1.default.equal(payload.type, "template");
    const template = payload.template;
    strict_1.default.equal(template.name, "school_diary_update");
    strict_1.default.equal(template.language.code, "en_US");
    strict_1.default.equal(template.components.length, 1);
    strict_1.default.equal(template.components[0].parameters.length, 6);
    strict_1.default.equal(template.components[0].parameters[0].text, "Sunrise Academy");
    strict_1.default.equal(template.components[0].parameters[1].text, "Amani Otieno (Grade 4 East)");
    strict_1.default.equal(template.components[0].parameters[2].text, "2026-05-12");
    strict_1.default.equal(template.components[0].parameters[3].text, "Mathematics");
    strict_1.default.equal(template.components[0].parameters[4].text, "Exercise 4B questions 1 to 6");
    strict_1.default.equal(template.components[0].parameters[5].text, "Well focused in class");
});
(0, node_test_1.default)("isValidFirestoreId validates document IDs strictly", () => {
    strict_1.default.equal((0, whatsapp_helpers_1.isValidFirestoreId)("dry_1735000000_0"), true);
    strict_1.default.equal((0, whatsapp_helpers_1.isValidFirestoreId)("abc-123"), true);
    strict_1.default.equal((0, whatsapp_helpers_1.isValidFirestoreId)(""), false);
    strict_1.default.equal((0, whatsapp_helpers_1.isValidFirestoreId)("../secret"), false);
    strict_1.default.equal((0, whatsapp_helpers_1.isValidFirestoreId)("bad id"), false);
    strict_1.default.equal((0, whatsapp_helpers_1.isValidFirestoreId)("a".repeat(129)), false);
});
//# sourceMappingURL=whatsapp_helpers.test.js.map