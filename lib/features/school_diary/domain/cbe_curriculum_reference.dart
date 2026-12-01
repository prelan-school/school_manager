class CbeDiaryTemplate {
  const CbeDiaryTemplate({
    required this.id,
    required this.title,
    required this.subjectId,
    required this.learningAreaLabel,
    required this.coreCompetency,
    required this.coreValue,
    required this.pciFocus,
    required this.homeworkSummary,
    required this.cslActivity,
    required this.teacherNote,
  });

  final String id;
  final String title;
  final String subjectId;
  final String learningAreaLabel;
  final String coreCompetency;
  final String coreValue;
  final String pciFocus;
  final String homeworkSummary;
  final String cslActivity;
  final String teacherNote;
}

/// Official Kenya Institute of Curriculum Development (KICD)
/// Basic Education Curriculum Framework (BECF) CBE reference catalog.
class CbeCurriculumReference {
  const CbeCurriculumReference._();

  static const String sourceUrl = 'https://kicd.ac.ke/';

  /// 7 Core Competencies under KICD BECF.
  static const List<String> coreCompetencies = [
    'Communication & Collaboration',
    'Critical Thinking & Problem Solving',
    'Imagination & Creativity',
    'Citizenship',
    'Digital Literacy',
    'Learning to Learn',
    'Self-Efficacy',
  ];

  /// 11 Core Ethical Values integrated across KICD CBE learning areas.
  static const List<String> coreValues = [
    'Love',
    'Responsibility',
    'Respect',
    'Unity',
    'Peace',
    'Patriotism',
    'Social Justice',
    'Integrity',
    'Care',
    'Excellence',
    'Dignity',
  ];

  /// Pertinent & Contemporary Issues (PCIs) embedded in KICD lesson & diary logs.
  static const List<String> pertinentContemporaryIssues = [
    'Environmental Conservation',
    'Health, Hygiene & Nutrition',
    'Financial Literacy',
    'Life Skills & Values Education',
    'Safety & Disaster Risk Reduction',
    'Digital Citizenship',
    'Civic & Social Responsibility',
  ];

  /// KICD Learning Areas by education tier.
  static const Map<String, List<String>> learningAreasByTier = {
    'Pre-Primary (PP1–PP2)': [
      'Language Activities',
      'Mathematical Activities',
      'Environmental Activities',
      'Psychomotor & Creative Activities',
      'Religious Education Activities',
    ],
    'Lower Primary (Grades 1–3)': [
      'Literacy & Indigenous Languages',
      'Kiswahili / Kenya Sign Language',
      'English Language Activities',
      'Mathematical Activities',
      'Environmental Activities',
      'Hygiene & Nutrition Activities',
      'Movement & Creative Activities',
      'Religious Education',
    ],
    'Upper Primary (Grades 4–6)': [
      'Mathematics',
      'English',
      'Kiswahili / Kenya Sign Language',
      'Science & Technology',
      'Social Studies',
      'Agriculture & Nutrition',
      'Creative Arts',
      'Religious Education (CRE/IRE/HRE)',
    ],
    'Junior School (Grades 7–9)': [
      'Mathematics',
      'English & Literature',
      'Kiswahili / KSL',
      'Integrated Science',
      'Social Studies',
      'Pre-Technical Studies',
      'Agriculture & Nutrition',
      'Creative Arts & Sports',
      'Religious Education',
    ],
  };

  /// Ready-to-use preexisting CBE diary templates aligned to KICD strands.
  static const List<CbeDiaryTemplate> preexistingDiaryTemplates = [
    CbeDiaryTemplate(
      id: 'tpl_cbe_math_inquiry',
      title: 'Numeracy & Financial Inquiry (Fractions / Ratios)',
      subjectId: 'sub_math',
      learningAreaLabel: 'Mathematics',
      coreCompetency: 'Critical Thinking & Problem Solving',
      coreValue: 'Responsibility',
      pciFocus: 'Financial Literacy',
      homeworkSummary:
          'Complete practical fraction & decimal equivalence tasks and check real household price tags or measurements.',
      cslActivity:
          'Compare two grocery items at home with your guardian and record their unit fractions/costs.',
      teacherNote:
          'Encouraged learners to justify problem-solving steps with peers.',
    ),
    CbeDiaryTemplate(
      id: 'tpl_cbe_sci_env',
      title: 'Science Investigation & Environmental Stewardship',
      subjectId: 'sub_sci',
      learningAreaLabel: 'Integrated Science / Science & Technology',
      coreCompetency: 'Imagination & Creativity',
      coreValue: 'Care',
      pciFocus: 'Environmental Conservation',
      homeworkSummary:
          'Observe and sketch local plant structures or water conservation practices in the science journal.',
      cslActivity:
          'Inspect compound water taps or garden plants with family and help water or tidy one green space.',
      teacherNote:
          'Observed strong curiosity during group inquiry and careful handling of lab materials.',
    ),
    CbeDiaryTemplate(
      id: 'tpl_cbe_eng_comm',
      title: 'Literacy Reading, Citation & Values Reflection',
      subjectId: 'sub_eng',
      learningAreaLabel: 'English Literacy',
      coreCompetency: 'Communication & Collaboration',
      coreValue: 'Integrity',
      pciFocus: 'Life Skills & Values Education',
      homeworkSummary:
          'Read 20 minutes aloud with a guardian and write two evidence-supported sentences from the passage.',
      cslActivity:
          'Share one short story lesson on honesty and respectful listening with family at home.',
      teacherNote:
          'Practiced attentive listening and evidence citation in peer reading pairs.',
    ),
    CbeDiaryTemplate(
      id: 'tpl_cbe_csl_hygiene',
      title: 'Community Service Learning (CSL) & Hygiene Routine',
      subjectId: 'sub_sci',
      learningAreaLabel: 'Health, Hygiene & Community Service',
      coreCompetency: 'Citizenship',
      coreValue: 'Unity',
      pciFocus: 'Health, Hygiene & Nutrition',
      homeworkSummary:
          'Complete the weekly personal hygiene & safe clean-water checklist in your learner portfolio.',
      cslActivity:
          'Assist family in organizing shared study/living spaces and checking clean drinking-water storage.',
      teacherNote:
          'Demonstrated leadership and empathy during morning class stewardship routine.',
    ),
    CbeDiaryTemplate(
      id: 'tpl_cbe_digital_learn',
      title: 'Digital Literacy & Self-Directed Learning Reflection',
      subjectId: 'sub_math',
      learningAreaLabel: 'Cross-Curricular Digital Inquiry',
      coreCompetency: 'Digital Literacy',
      coreValue: 'Excellence',
      pciFocus: 'Digital Citizenship',
      homeworkSummary:
          'Review today’s learning targets and write 3 reflection points on what went well and what needs support.',
      cslActivity:
          'Practice safe, supervised educational research or keyboarding with guardian sign-off.',
      teacherNote:
          'Built self-efficacy by setting personal improvement goals for tomorrow’s lesson.',
    ),
  ];
}
