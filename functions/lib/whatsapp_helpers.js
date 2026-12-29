"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.normalizeKenyaWhatsAppNumber = normalizeKenyaWhatsAppNumber;
exports.maskPhoneNumber = maskPhoneNumber;
exports.sanitizeTemplateParam = sanitizeTemplateParam;
exports.formatDiaryNoteAndTags = formatDiaryNoteAndTags;
exports.buildDiaryTemplatePayload = buildDiaryTemplatePayload;
exports.isValidFirestoreId = isValidFirestoreId;
/**
 * Normalizes a guardian phone number to digits-only international format
 * expected by Meta WhatsApp Cloud API (`to` field), defaulting local Kenyan
 * formats (07..., 01..., 7..., 1...) to country code 254.
 */
function normalizeKenyaWhatsAppNumber(raw) {
    if (typeof raw !== "string")
        return null;
    let cleaned = raw.trim().replace(/[\s\-().]/g, "");
    if (!cleaned)
        return null;
    if (cleaned.startsWith("+")) {
        cleaned = cleaned.slice(1);
    }
    else if (cleaned.startsWith("00")) {
        cleaned = cleaned.slice(2);
    }
    if (!/^\d+$/.test(cleaned)) {
        return null;
    }
    // Local Kenyan mobile format: 07XXXXXXXX or 01XXXXXXXX
    if (cleaned.length === 10 && (cleaned.startsWith("07") || cleaned.startsWith("01"))) {
        return `254${cleaned.slice(1)}`;
    }
    // Short Kenyan mobile format without leading 0: 7XXXXXXXX or 1XXXXXXXX
    if (cleaned.length === 9 && (cleaned.startsWith("7") || cleaned.startsWith("1"))) {
        return `254${cleaned}`;
    }
    // Full Kenyan international format: 2547XXXXXXXX or 2541XXXXXXXX
    if (cleaned.length === 12 && cleaned.startsWith("254")) {
        return cleaned;
    }
    // Allow other valid E.164 international numbers (10-15 digits)
    if (cleaned.length >= 10 && cleaned.length <= 15 && !cleaned.startsWith("0")) {
        return cleaned;
    }
    return null;
}
/**
 * Masks a normalized digits-only phone number for safe storage in status logs.
 */
function maskPhoneNumber(digits) {
    if (!digits || digits.length < 6)
        return null;
    const last3 = digits.slice(-3);
    const cc = digits.startsWith("254") ? "254" : digits.slice(0, Math.min(3, digits.length - 4));
    return `+${cc} *** *** ${last3}`;
}
/**
 * Meta Cloud API rejects template body parameters containing newlines, tabs,
 * or more than 4 consecutive spaces. Collapse whitespace and cap length safely.
 */
function sanitizeTemplateParam(raw, fallback, maxLength = 300) {
    const str = typeof raw === "string" ? raw : "";
    const collapsed = str.replace(/[\r\n\t]+/g, " ").replace(/\s+/g, " ").trim();
    if (!collapsed)
        return fallback;
    if (collapsed.length <= maxLength)
        return collapsed;
    return `${collapsed.slice(0, Math.max(1, maxLength - 3)).trimEnd()}...`;
}
function formatDiaryNoteAndTags(input) {
    const parts = [];
    const note = (input.teacherNote ?? "").replace(/[\r\n\t]+/g, " ").replace(/\s+/g, " ").trim();
    if (note)
        parts.push(note);
    const tags = [];
    if (input.coreCompetency?.trim())
        tags.push(`Skill: ${input.coreCompetency.trim()}`);
    if (input.coreValue?.trim())
        tags.push(`Value: ${input.coreValue.trim()}`);
    if (input.pciFocus?.trim())
        tags.push(`Topic: ${input.pciFocus.trim()}`);
    if (input.cslActivity?.trim())
        tags.push(`Home Activity: ${input.cslActivity.trim()}`);
    if (tags.length > 0) {
        parts.push(tags.join(" | "));
    }
    return sanitizeTemplateParam(parts.join(" — "), "None", 500);
}
/**
 * Builds positional body parameters for the approved Meta Utility template
 * (default name: `school_diary_update`, 6 body variables {{1}}..{{6}}):
 *   {{1}} School Name
 *   {{2}} Learner Name (Class)
 *   {{3}} Entry Date
 *   {{4}} Learning Area / Subject
 *   {{5}} Homework Summary
 *   {{6}} Teacher Note & CBE Tags
 */
function buildDiaryTemplatePayload(params) {
    const { to, templateName, languageCode, diary } = params;
    const learnerWithClass = diary.classroomLabel.trim()
        ? `${diary.learnerName} (${diary.classroomLabel})`
        : diary.learnerName;
    return {
        messaging_product: "whatsapp",
        to,
        type: "template",
        template: {
            name: templateName,
            language: { code: languageCode },
            components: [
                {
                    type: "body",
                    parameters: [
                        { type: "text", text: sanitizeTemplateParam(diary.schoolName, "School Portal", 100) },
                        { type: "text", text: sanitizeTemplateParam(learnerWithClass, "Learner", 140) },
                        { type: "text", text: sanitizeTemplateParam(diary.entryDate, "Today", 40) },
                        { type: "text", text: sanitizeTemplateParam(diary.subjectLabel, "General", 120) },
                        { type: "text", text: sanitizeTemplateParam(diary.homeworkSummary, "See portal", 360) },
                        { type: "text", text: formatDiaryNoteAndTags(diary) },
                    ],
                },
            ],
        },
    };
}
function isValidFirestoreId(raw) {
    return (typeof raw === "string" &&
        raw.length > 0 &&
        raw.length <= 128 &&
        /^[a-zA-Z0-9_-]+$/.test(raw));
}
//# sourceMappingURL=whatsapp_helpers.js.map