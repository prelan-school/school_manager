class GuideCallout {
  const GuideCallout({
    required this.title,
    required this.body,
    this.tone = GuideCalloutTone.info,
  });

  final String title;
  final String body;
  final GuideCalloutTone tone;
}

enum GuideCalloutTone { info, tip, note }

class GuideSubsection {
  const GuideSubsection({
    required this.id,
    required this.title,
    required this.summary,
    this.steps = const [],
    this.bullets = const [],
  });

  final String id;
  final String title;
  final String summary;
  final List<String> steps;
  final List<String> bullets;
}

class GuideTableData {
  const GuideTableData({
    required this.headers,
    required this.rows,
    this.caption,
  });

  final String? caption;
  final List<String> headers;
  final List<List<String>> rows;
}

class GuideSection {
  const GuideSection({
    required this.id,
    required this.number,
    required this.title,
    required this.audience,
    required this.summary,
    this.subsections = const [],
    this.table,
    this.callout,
  });

  final String id;
  final String number;
  final String title;
  final String audience;
  final String summary;
  final List<GuideSubsection> subsections;
  final GuideTableData? table;
  final GuideCallout? callout;
}

const String scholaUserGuideEdition = 'Edition 2026 · School Operations Manual';

const List<GuideSection> scholaUserGuideSections = [
  GuideSection(
    id: 'sec-01',
    number: '01',
    title: 'Getting Started & Workspace Basics',
    audience: 'All Users',
    summary:
        'Sign in with your school email or Google account, stay signed in automatically, and move cleanly between pages.',
    subsections: [
      GuideSubsection(
        id: 'sec-01-signin',
        title: 'Signing In & Verifying Your Account',
        summary:
            'Your school administrator registers your email address before your first visit. Sign in using either your email and password or Google.',
        steps: [
          'Open the Schola portal in your browser and enter your registered school email address and password, or select Continue with Google.',
          'If this is your first email sign-in, open the verification link sent to your inbox, then select "I\'ve Verified — Continue" to enter your dashboard.',
          'Once verified and signed in, future visits open your dashboard automatically without asking you to sign in again.',
          'To reset a forgotten password before signing in, choose "Forgot / reset password?" on the sign-in card. Once signed in, use Settings > Update Password anytime.',
        ],
      ),
      GuideSubsection(
        id: 'sec-01-navigation',
        title: 'Everyday Controls & Shortcuts',
        summary:
            'Key tools stay anchored along the top bar and side menu across desktop, tablet, and phone screens.',
        bullets: [
          'Left Navigation Menu: Organized into Daily Operations, Learner Progress, Curriculum & Lessons, and Administration & Mapping. Collapse or expand it using the sidebar button at the top left.',
          'Quick Jump (Ctrl + K / Cmd + K): Press the keyboard shortcut or click Quick Jump in the top bar to search pages, learners, or classrooms immediately.',
          'Academic Year Switcher: Switch between Planned, Active, and Archived school years at the top right to review timetables, schemes, lessons, and assessments for that year.',
          'Theme & Language: Switch between Light and Dark appearance under Settings, and toggle English or Kiswahili on the sign-in screen.',
        ],
      ),
    ],
    callout: GuideCallout(
      title: 'Good to Know',
      body:
          'Teachers and parents do not self-register. If your email is not recognized, ask your school administrator to add it under Staff & Guardian Access.',
      tone: GuideCalloutTone.tip,
    ),
  ),
  GuideSection(
    id: 'sec-02',
    number: '02',
    title: 'Roles & What You Can See',
    audience: 'All Users',
    summary:
        'Each person sees only the workspaces and records appropriate for their school role.',
    table: GuideTableData(
      caption: 'Access Summary by School Role',
      headers: ['Workspace Area', 'Administrator', 'Teacher', 'Parent / Guardian'],
      rows: [
        [
          'Home & Calendar',
          'Full school events, daily alerts, and priority summary',
          'Class events, teaching checklist, and schedule',
          'School & child calendar events and daily summary',
        ],
        [
          'Timetable & Class Register',
          'Configure days, streams, periods, and take roll call',
          'View My Teaching Matrix timetable; record daily attendance for assigned classes',
          'View linked child timetable & attendance on Child Details',
        ],
        [
          'Learners & Reports',
          'All enrolled, graduated, and transferred cohorts',
          'View learners and reports for assigned class teacher streams',
          'Linked children only (switch children in sidebar)',
        ],
        [
          'Diary & Assessment Books',
          'Write notes, review sign-offs, and record/audit scores',
          'Send diary notes to assigned classes; grade assigned subjects',
          'Read diary notes, sign off homework, and view mastery',
        ],
        [
          'Schemes & Lesson Plans',
          'Manage school-wide schemes, rubrics, and lesson plans',
          'View and manage schemes and lesson plans for assigned subjects',
          'Not shown',
        ],
        [
          'Setup, Users & Rollover',
          'Full setup, spreadsheet imports, rollover, and archives',
          'Not shown',
          'Not shown',
        ],
      ],
    ),
    callout: GuideCallout(
      title: 'Multiple Children in One Family',
      body:
          'Parents with more than one child at the school can switch between children from the Active Child Profile selector at the top of the left sidebar.',
      tone: GuideCalloutTone.info,
    ),
  ),
  GuideSection(
    id: 'sec-03',
    number: '03',
    title: 'Home Dashboard & School Calendar',
    audience: 'All Users',
    summary:
        'Start each morning with a clear summary strip, prioritized tasks, and a shared school calendar.',
    subsections: [
      GuideSubsection(
        id: 'sec-03-home',
        title: 'Daily Overview & Attention Checklist',
        summary:
            'The Home screen highlights what matters most for your role today.',
        bullets: [
          'Summary Cards: See today\'s attendance status, active lessons, upcoming events, and mastery highlights at a glance.',
          'What Needs Attention Today: Direct action items such as unmarked registers, pending parent diary sign-offs, or upcoming lessons.',
          'Priority School Insights (Administrators): Highlights pacing gaps, class averages, and operational priorities across the school.',
        ],
      ),
      GuideSubsection(
        id: 'sec-03-calendar',
        title: 'Using the School Calendar',
        summary:
            'Keep track of exams, term holidays, meetings, sports days, and classroom activities in one view.',
        steps: [
          'Select any category filter (All, Holiday, Exam, Meeting, Sports, Event) to focus the calendar.',
          'Click any date cell on the calendar to open the Day Events window and read full event details.',
          'Administrators and Teachers can select Add Event inside the calendar dialog to publish school-wide or class-specific dates.',
        ],
      ),
    ],
  ),
  GuideSection(
    id: 'sec-04',
    number: '04',
    title: 'Timetable & Daily Attendance',
    audience: 'Administrators & Teachers',
    summary:
        'Organize weekly class periods and mark daily attendance in seconds.',
    subsections: [
      GuideSubsection(
        id: 'sec-04-timetable',
        title: 'Weekly Timetable, My Teaching Matrix & Day Mapping',
        summary:
            'Teachers open directly to their own green-highlighted Days by Classes and Learning Areas table, while administrators configure school-wide schedules and day mapping.',
        steps: [
          'Open Timetable & Days from Daily Operations. Teachers automatically see My Teaching Matrix showing only their mapped days, classes/streams, periods, time slots, and learning areas highlighted in green.',
          'Filter My Teaching Matrix by a specific assigned learning area or review your scheduled classes across mapped school days.',
          'Administrators can switch between My Teaching Matrix, Single Class Schedule, and School-Wide Day Matrix, or configure Day Mapping, Class Streams, Teacher, Learning Area, Time Range, and Room assignments.',
        ],
      ),
      GuideSubsection(
        id: 'sec-04-register',
        title: 'Taking the Daily Class Register',
        summary:
            'Record attendance statuses accurately with fast one-click shortcuts.',
        steps: [
          'Open Class Register, pick the date and classroom, and review the learner list.',
          'Mark each learner as Present, Late, Absent, or Excused.',
          'Use Mark All Present to start from a full class, or Same as Yesterday to carry forward the previous school day\'s statuses and adjust exceptions.',
          'Staff members can optionally check the Uniform Check box during morning roll call.',
        ],
      ),
    ],
    callout: GuideCallout(
      title: 'Attendance Privacy',
      body:
          'Parents see their child\'s daily attendance history on the Child Details page, while internal staff uniform notes remain visible only to teachers and administrators.',
      tone: GuideCalloutTone.note,
    ),
  ),
  GuideSection(
    id: 'sec-05',
    number: '05',
    title: 'Learners Directory, Profiles & Official Reports',
    audience: 'All Users',
    summary:
        'Browse enrolled learners, review historical graduate and transfer cohorts, and print clean PDF student reports.',
    subsections: [
      GuideSubsection(
        id: 'sec-05-directory',
        title: 'Enrolled, Graduated & Transferred Learners',
        summary:
            'Currently enrolled learners always stay visible regardless of which Academic Year you are inspecting.',
        bullets: [
          'Enrolled Tab: Shows every active student across all classrooms. Filter by classroom or search by learner name or admission number.',
          'Graduated & Transferred Tabs: Displays learners who exited the school, neatly grouped by Cohort Year (for example, Class of 2026) so historical records never clutter current classes.',
          'Re-Enroll & Export: Administrators can re-enroll a previously exited learner back into an active class or click Export CSV for a spreadsheet roster.',
        ],
      ),
      GuideSubsection(
        id: 'sec-05-profile',
        title: 'Learner Details & Printable PDF Report',
        summary:
            'Click any learner card to open their complete longitudinal profile.',
        steps: [
          'Filter the profile by timeframe (This Week, This Month, Full Year, or All Time) to inspect subject mastery progress, growth charts, attendance breakdown, and diary history.',
          'Click Print / Save PDF to generate an official formatted learner report ready to print or save as a PDF.',
          'Administrators and Teachers can edit learner details (name, guardian contact, transport zone, or enrollment status including Graduation or Transfer) using the Edit Profile action.',
        ],
      ),
    ],
  ),
  GuideSection(
    id: 'sec-06',
    number: '06',
    title: 'School Diary & Assessment Books',
    audience: 'All Users',
    summary:
        'Connect classroom learning with families through daily diary sign-offs and competency-based mastery tracking.',
    subsections: [
      GuideSubsection(
        id: 'sec-06-diary',
        title: 'CBE School Diary & Parent Sign-Off',
        summary:
            'Teachers send structured daily notes and homework reminders; guardians confirm they have reviewed them.',
        steps: [
          'Open School Diary and choose Add Entry for an individual learner, or Class Broadcast to notify an entire classroom at once.',
          'Pick a ready-made CBE template to auto-fill competency, core values, and reflection prompts, or write a custom note.',
          'Parents open their child\'s profile or diary feed and click Sign Off Diary to confirm receipt. Teachers can filter Pending Sign-Off vs Signed to follow up.',
        ],
      ),
      GuideSubsection(
        id: 'sec-06-assessments',
        title: 'Assessment Books & Mastery Rubrics',
        summary:
            'Evaluate learner performance across four standard CBE mastery levels.',
        bullets: [
          'Mastery Scale: EE = Exceeding Expectations (75–100%), ME = Meeting Expectations (50–74%), AE = Approaching Expectations (25–49%), BE = Below Expectations (0–24%).',
          'Class Matrix: Record scores across an entire class and substrand side by side.',
          'Student Book: Inspect an individual learner\'s portfolio and print their Official CBE Report Card.',
          'Scheme Audit & Evaluations Log: Verify which substrands have been assessed and review or filter every logged evaluation.',
        ],
      ),
    ],
  ),
  GuideSection(
    id: 'sec-07',
    number: '07',
    title: 'Schemes of Work & Lesson Plans',
    audience: 'Administrators & Teachers',
    summary:
        'Plan term-by-term curriculum coverage and track lesson delivery against target periods.',
    subsections: [
      GuideSubsection(
        id: 'sec-07-schemes',
        title: 'Organizing Schemes of Work',
        summary:
            'Build clear term structures for each grade and subject, shared automatically across all streams in that grade.',
        bullets: [
          'Select the Grade, Subject, and Term (Term 1, Term 2, or Term 3).',
          'Create Strands (broad topic headings) and Substrands (specific units with a unique substrand code, week range, learning outcomes, target lessons, teaching resources, assessment methods, and registered EE/ME/AE/BE rubric codes). Every stream in the grade shares and teaches from the same scheme.',
          'To upload many rows at once, download the Schemes template (which uses the grade column) and Upload Support Guide from Templates.',
        ],
      ),
      GuideSubsection(
        id: 'sec-07-lessons',
        title: 'Creating & Tracking Lesson Plans',
        summary:
            'Link each daily lesson directly to a Scheme Substrand so syllabus coverage updates automatically.',
        steps: [
          'Open Lesson Plans and click New Lesson Plan (or upload multiple plans via spreadsheet).',
          'Pick the classroom, subject, and matching substrand. Instructional fields from the scheme carry over automatically so you only adjust what is specific to that day.',
          'Update lesson status from Planned to In Progress or Taught once delivered so school pacing reflects real classroom progress.',
        ],
      ),
    ],
  ),
  GuideSection(
    id: 'sec-08',
    number: '08',
    title: 'Administration, Analytics & Families',
    audience: 'Administrators',
    summary:
        'Monitor curriculum pacing, staff workload, household links, user accounts, and custom profile fields.',
    subsections: [
      GuideSubsection(
        id: 'sec-08-coverage',
        title: 'Coverage, Classrooms & Families',
        summary:
            'Turn daily teaching and attendance records into clear operational visibility.',
        bullets: [
          'Coverage & Attribution: Inspect Classrooms & Teachers pacing, Teacher Workload (delivered lessons vs logged assessments), Substrand Pacing, Performance Trends, and the year-grouped Activity Trail.',
          'Classrooms & Teachers: Drill down into any stream to view room codes, homeroom class teachers, enrollment counts, and subject coverage.',
          'Families & Bus Zones: Group learners by guardian household, assign transport catchment zones, and monitor guardian diary sign-off rates.',
        ],
      ),
      GuideSubsection(
        id: 'sec-08-access',
        title: 'Staff & Guardian Access & Custom Fields',
        summary:
            'Control who can sign in and tailor learner or staff profiles to fit your school.',
        steps: [
          'Open Staff & Guardian Access to add administrator, teacher, or parent email accounts and link parents directly to their children.',
          'Open Custom Fields & Layout to add extra school-specific fields (for example, medical notes, house/team, or transport card number) to Learner, Teacher, or Classroom forms.',
        ],
      ),
    ],
  ),
  GuideSection(
    id: 'sec-09',
    number: '09',
    title: 'School Setup, Spreadsheets & Annual Rollover',
    audience: 'Administrators',
    summary:
        'Configure core school structures, bulk-edit spreadsheets safely with live codes, and transition cleanly between school years.',
    subsections: [
      GuideSubsection(
        id: 'sec-09-setup',
        title: 'School Setup & Readiness Checklist',
        summary:
            'Work through the 5-step checklist in School Setup when onboarding your school or starting a new term.',
        bullets: [
          'Manage Subjects, Classrooms, Teachers, Learners, Content Codes (Learning Resources, Assessment Methods, Competencies, Core Values, PCIs, and Rubrics), and Academic Years (Planned, Active, or Archived) from dedicated tabs.',
          'Use the Archive Vault tab to inspect or restore deleted or archived records whenever needed.',
        ],
      ),
      GuideSubsection(
        id: 'sec-09-spreadsheets',
        title: 'Spreadsheet Templates & Upload Support Guide',
        summary:
            'Always follow the recommended upload order and export the Upload Support Guide so every code matches your school setup.',
        steps: [
          'Recommended Import Order: (1) Subjects, Classrooms & Teachers -> (2) Learners Roster -> (3) Schemes of Work -> (4) Lesson Plans -> (5) Assessment Scores.',
          'Open Templates in School Setup (or Schemes / Lessons / Assessments) and download the Upload Support Guide (.html or PDF) alongside your template.',
          'Copy exact grade labels (for Schemes), subject codes, classroom names (for Lesson Plans and Learners), substrand codes, resource/method/rubric codes, and admission numbers directly from the guide into your spreadsheet before uploading.',
        ],
      ),
      GuideSubsection(
        id: 'sec-09-rollover',
        title: 'Running the Annual Year Rollover',
        summary:
            'Advance all enrolled classes smoothly at the end of an academic year without losing past records.',
        steps: [
          'Open School Setup > Academic Years and select Run Annual Rollover.',
          'Confirm the source year and target year, review each class\'s promotion mapping (for example, Grade 4 moves to Grade 5, and final-year learners graduate into Class of YYYY), and optionally copy or carry forward scheme templates.',
          'Run the rollover. If anything needs adjustment afterward, a safe rollback option is available in the Academic Years history.',
        ],
      ),
    ],
    callout: GuideCallout(
      title: 'Why Active Learners Stay Visible Across Years',
      body:
          'Switching the Academic Year selector changes year-specific curriculum, timetables, lessons, and assessments. Active students remain in the Enrolled roster at all times, while graduates and transfers are organized neatly by their exit cohort year.',
      tone: GuideCalloutTone.tip,
    ),
  ),
  GuideSection(
    id: 'sec-10',
    number: '10',
    title: 'Quick Reference & Common Questions',
    audience: 'All Users',
    summary:
        'Direct answers to the questions school staff and parents ask most often.',
    table: GuideTableData(
      caption: 'Frequently Asked Questions',
      headers: ['Question', 'Direct Answer'],
      rows: [
        [
          'How do I save this guide or a student report as a PDF?',
          'Click Print / Save PDF (or Save / Print as PDF), then choose "Save as PDF" as the printer destination. All Table of Contents and navigation links stay clickable inside the PDF.',
        ],
        [
          'Why did my Google Sign-In window not appear?',
          'Your browser blocked the sign-in pop-up. Allow pop-ups for the Schola web address in your browser bar and click Continue with Google again.',
        ],
        [
          'My email verification link was clicked, why am I still on the verification card?',
          'Click "I\'ve Verified — Continue" on the verification card so Schola refreshes your verification status and opens your dashboard.',
        ],
        [
          'Where do I find exact codes before editing Lesson Plan or Score spreadsheets?',
          'Open Templates in School Setup and download the Upload Field & Code Guide (.html) or School Reference Codes (.csv). It lists every live subject, classroom, strand, and substrand code.',
        ],
        [
          'How do parents view another child if they have two children enrolled?',
          'Open the left sidebar and pick the other child from the Active Child Profile dropdown at the top.',
        ],
        [
          'What happens to a learner\'s past grades after they graduate or transfer?',
          'Their entire assessment, attendance, and diary history stays intact under Learners Directory > Graduated (or Transferred), grouped by cohort year.',
        ],
      ],
    ),
  ),
];

String _esc(String raw) {
  return raw
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&#39;');
}

/// Builds a neat, Adobe-manual-style standalone Web & PDF User Guide with a
/// clickable Table of Contents, desktop sidebar rail, Previous/Next/Back-to-TOC
/// section navigation links, and clean A4 print pagination.
String buildScholaUserGuideHtml() {
  final buf = StringBuffer();
  buf.writeln('<!DOCTYPE html>');
  buf.writeln('<html lang="en">');
  buf.writeln('<head>');
  buf.writeln('<meta charset="UTF-8">');
  buf.writeln(
    '<meta name="viewport" content="width=device-width, initial-scale=1.0">',
  );
  buf.writeln('<title>Schola User Guide</title>');
  buf.writeln('''<style>
  :root {
    --ink: #0F172A;
    --ink-soft: #334155;
    --muted: #64748B;
    --line: #CBD5E1;
    --line-light: #E2E8F0;
    --bg: #F1F5F9;
    --paper: #FFFFFF;
    --subtle: #F8FAFC;
    --accent: #1D4ED8;
    --accent-dark: #1E3A8A;
    --accent-soft: #EFF6FF;
    --accent-line: #BFDBFE;
    --tip-bg: #ECFDF5;
    --tip-line: #A7F3D0;
    --tip-ink: #065F46;
    --note-bg: #FFFBEB;
    --note-line: #FDE68A;
    --note-ink: #92400E;
  }

  * { box-sizing: border-box; }

  html {
    scroll-behavior: smooth;
    scroll-padding-top: 72px;
  }

  body {
    margin: 0;
    color: var(--ink);
    background: var(--bg);
    font-family: "Segoe UI", -apple-system, BlinkMacSystemFont, "Helvetica Neue", Arial, sans-serif;
    font-size: 14px;
    line-height: 1.55;
  }

  /* Top web utility bar (hidden in print/PDF) */
  .topbar {
    position: sticky;
    top: 0;
    z-index: 40;
    background: rgba(255, 255, 255, 0.96);
    backdrop-filter: blur(8px);
    border-bottom: 1px solid var(--line-light);
    padding: 10px 20px;
  }

  .topbar-inner {
    max-width: 1180px;
    margin: 0 auto;
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
  }

  .brand {
    display: flex;
    align-items: center;
    gap: 10px;
    text-decoration: none;
    color: var(--ink);
  }

  .brand-mark {
    width: 30px;
    height: 30px;
    border-radius: 7px;
    background: var(--ink);
    color: #FFFFFF;
    display: inline-flex;
    align-items: center;
    justify-content: center;
    font-weight: 800;
    font-size: 14px;
    letter-spacing: -0.02em;
  }

  .brand-title {
    font-weight: 700;
    font-size: 14.5px;
    letter-spacing: -0.01em;
  }

  .brand-sub {
    font-size: 11.5px;
    color: var(--muted);
  }

  .topbar-actions {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 8px;
  }

  .search-box {
    width: 240px;
    padding: 7px 11px;
    border-radius: 7px;
    border: 1px solid var(--line);
    font-size: 12.5px;
    color: var(--ink);
    background: #FFFFFF;
  }

  .search-box:focus {
    outline: 2px solid var(--accent-line);
    border-color: var(--accent);
  }

  .btn {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    padding: 7px 13px;
    border-radius: 7px;
    border: 1px solid var(--line);
    background: #FFFFFF;
    color: var(--ink);
    font-size: 12.5px;
    font-weight: 600;
    text-decoration: none;
    cursor: pointer;
  }

  .btn:hover { background: var(--subtle); }

  .btn.primary {
    background: var(--accent);
    border-color: var(--accent);
    color: #FFFFFF;
  }

  .btn.primary:hover { background: var(--accent-dark); }

  /* Two-column editorial workspace on web */
  .layout {
    max-width: 1180px;
    margin: 24px auto 64px;
    padding: 0 20px;
    display: grid;
    grid-template-columns: 265px minmax(0, 1fr);
    gap: 24px;
    align-items: start;
  }

  .rail {
    position: sticky;
    top: 72px;
    background: var(--paper);
    border: 1px solid var(--line-light);
    border-radius: 10px;
    padding: 16px 14px;
    max-height: calc(100vh - 96px);
    overflow-y: auto;
  }

  .rail-title {
    font-size: 11px;
    font-weight: 800;
    letter-spacing: 0.08em;
    text-transform: uppercase;
    color: var(--muted);
    padding: 0 8px 10px;
    border-bottom: 1px solid var(--line-light);
    margin-bottom: 10px;
  }

  .rail-link {
    display: flex;
    align-items: baseline;
    gap: 8px;
    padding: 6px 8px;
    border-radius: 6px;
    text-decoration: none;
    color: var(--ink-soft);
    font-size: 12.5px;
    font-weight: 500;
    line-height: 1.35;
  }

  .rail-link:hover {
    background: var(--accent-soft);
    color: var(--accent);
  }

  .rail-link.active {
    background: var(--accent-soft);
    color: var(--accent);
    font-weight: 700;
  }

  .rail-num {
    font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace;
    font-size: 11px;
    font-weight: 700;
    color: var(--muted);
    min-width: 18px;
  }

  .rail-sub {
    display: block;
    padding: 3px 8px 3px 34px;
    font-size: 11.5px;
    color: var(--muted);
    text-decoration: none;
    border-radius: 5px;
  }

  .rail-sub:hover {
    color: var(--accent);
    background: var(--subtle);
  }

  /* Main document sheets */
  .manual {
    display: flex;
    flex-direction: column;
    gap: 20px;
  }

  .sheet {
    background: var(--paper);
    border: 1px solid var(--line-light);
    border-radius: 10px;
    padding: 36px 40px;
    box-shadow: 0 2px 10px rgba(15, 23, 42, 0.03);
  }

  /* Adobe-style Cover Sheet */
  .cover {
    border-top: 6px solid var(--ink);
    padding-top: 40px;
  }

  .eyebrow {
    font-size: 11px;
    font-weight: 800;
    letter-spacing: 0.12em;
    text-transform: uppercase;
    color: var(--accent);
    margin-bottom: 10px;
  }

  .cover h1 {
    margin: 0 0 10px;
    font-size: 34px;
    font-weight: 800;
    letter-spacing: -0.03em;
    line-height: 1.15;
    color: var(--ink);
  }

  .cover-lead {
    margin: 0 0 24px;
    font-size: 15.5px;
    color: var(--ink-soft);
    max-width: 680px;
  }

  .doc-meta {
    display: grid;
    grid-template-columns: repeat(3, minmax(0, 1fr));
    gap: 12px;
    padding: 14px 16px;
    background: var(--subtle);
    border: 1px solid var(--line-light);
    border-radius: 8px;
    margin-bottom: 24px;
  }

  .meta-label {
    font-size: 10.5px;
    font-weight: 700;
    text-transform: uppercase;
    letter-spacing: 0.06em;
    color: var(--muted);
  }

  .meta-val {
    font-size: 13px;
    font-weight: 600;
    color: var(--ink);
    margin-top: 2px;
  }

  .role-strip {
    display: grid;
    grid-template-columns: repeat(3, minmax(0, 1fr));
    gap: 12px;
  }

  .role-card {
    border: 1px solid var(--line-light);
    border-radius: 8px;
    padding: 14px;
    background: #FFFFFF;
  }

  .role-card h3 {
    margin: 0 0 6px;
    font-size: 13.5px;
    font-weight: 700;
    color: var(--ink);
  }

  .role-card p {
    margin: 0 0 10px;
    font-size: 12.5px;
    color: var(--ink-soft);
  }

  .role-card a {
    font-size: 12px;
    font-weight: 700;
    color: var(--accent);
    text-decoration: none;
  }

  .role-card a:hover { text-decoration: underline; }

  /* Table of Contents Sheet */
  .toc-head {
    display: flex;
    justify-content: space-between;
    align-items: baseline;
    border-bottom: 2px solid var(--ink);
    padding-bottom: 10px;
    margin-bottom: 18px;
  }

  .toc-head h2 {
    margin: 0;
    font-size: 21px;
    font-weight: 800;
    letter-spacing: -0.02em;
  }

  .toc-head span {
    font-size: 11.5px;
    font-weight: 700;
    text-transform: uppercase;
    letter-spacing: 0.08em;
    color: var(--muted);
  }

  .toc-list {
    list-style: none;
    margin: 0;
    padding: 0;
  }

  .toc-item {
    padding: 10px 0;
    border-bottom: 1px solid var(--line-light);
  }

  .toc-item:last-child { border-bottom: none; }

  .toc-row {
    display: flex;
    align-items: baseline;
    gap: 10px;
  }

  .toc-num {
    font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace;
    font-size: 12.5px;
    font-weight: 700;
    color: var(--accent);
    min-width: 24px;
  }

  .toc-link {
    font-size: 14.5px;
    font-weight: 700;
    color: var(--ink);
    text-decoration: none;
  }

  .toc-link:hover {
    color: var(--accent);
    text-decoration: underline;
  }

  .toc-leader {
    flex: 1;
    border-bottom: 1.5px dotted var(--line);
    margin: 0 6px;
    transform: translateY(-3px);
  }

  .toc-tag {
    font-size: 11.5px;
    font-weight: 600;
    color: var(--muted);
    white-space: nowrap;
  }

  .toc-desc {
    margin: 3px 0 0 34px;
    font-size: 12.5px;
    color: var(--ink-soft);
  }

  .toc-subs {
    margin: 6px 0 0 34px;
    display: flex;
    flex-wrap: wrap;
    gap: 6px 14px;
  }

  .toc-sublink {
    font-size: 12px;
    font-weight: 600;
    color: var(--accent);
    text-decoration: none;
  }

  .toc-sublink:hover { text-decoration: underline; }

  /* Section Styling */
  .sec-header {
    display: flex;
    flex-wrap: wrap;
    justify-content: space-between;
    align-items: flex-start;
    gap: 12px;
    border-bottom: 2px solid var(--ink);
    padding-bottom: 12px;
    margin-bottom: 16px;
  }

  .sec-kicker {
    font-size: 11px;
    font-weight: 800;
    letter-spacing: 0.09em;
    text-transform: uppercase;
    color: var(--accent);
    margin-bottom: 3px;
  }

  .sec-header h2 {
    margin: 0;
    font-size: 22px;
    font-weight: 800;
    letter-spacing: -0.02em;
    color: var(--ink);
  }

  .audience-badge {
    padding: 4px 10px;
    border-radius: 5px;
    border: 1px solid var(--accent-line);
    background: var(--accent-soft);
    color: var(--accent);
    font-size: 11.5px;
    font-weight: 700;
    white-space: nowrap;
  }

  .sec-summary {
    margin: 0 0 18px;
    font-size: 14.5px;
    color: var(--ink-soft);
  }

  .subsec {
    margin-top: 20px;
    padding-top: 16px;
    border-top: 1px solid var(--line-light);
    break-inside: avoid;
  }

  .subsec:first-of-type {
    margin-top: 8px;
    padding-top: 0;
    border-top: none;
  }

  .subsec h3 {
    margin: 0 0 6px;
    font-size: 16px;
    font-weight: 700;
    color: var(--ink);
  }

  .subsec p {
    margin: 0 0 10px;
    color: var(--ink-soft);
    font-size: 13.5px;
  }

  ol.steps {
    margin: 0;
    padding: 0;
    list-style: none;
    counter-reset: step-counter;
    display: flex;
    flex-direction: column;
    gap: 8px;
  }

  ol.steps li {
    counter-increment: step-counter;
    display: flex;
    align-items: flex-start;
    gap: 10px;
    background: var(--subtle);
    border: 1px solid var(--line-light);
    border-radius: 7px;
    padding: 10px 12px;
    font-size: 13.5px;
    color: var(--ink);
  }

  ol.steps li::before {
    content: counter(step-counter);
    flex: 0 0 22px;
    height: 22px;
    border-radius: 5px;
    background: var(--ink);
    color: #FFFFFF;
    font-size: 11.5px;
    font-weight: 700;
    display: inline-flex;
    align-items: center;
    justify-content: center;
    margin-top: 1px;
  }

  ul.bullets {
    margin: 0;
    padding-left: 18px;
    display: flex;
    flex-direction: column;
    gap: 7px;
  }

  ul.bullets li {
    font-size: 13.5px;
    color: var(--ink-soft);
  }

  ul.bullets li strong { color: var(--ink); }

  .table-wrap {
    overflow-x: auto;
    margin-top: 12px;
    border: 1px solid var(--line-light);
    border-radius: 8px;
    break-inside: avoid;
  }

  .table-caption {
    padding: 9px 12px;
    background: var(--subtle);
    border-bottom: 1px solid var(--line-light);
    font-size: 12px;
    font-weight: 700;
    text-transform: uppercase;
    letter-spacing: 0.05em;
    color: var(--muted);
  }

  table {
    width: 100%;
    border-collapse: collapse;
    font-size: 13px;
  }

  th, td {
    text-align: left;
    vertical-align: top;
    padding: 9px 12px;
    border-bottom: 1px solid var(--line-light);
  }

  th {
    background: var(--subtle);
    color: var(--ink);
    font-weight: 700;
    font-size: 12px;
  }

  tr:last-child td { border-bottom: none; }

  .callout {
    margin-top: 18px;
    border-radius: 8px;
    padding: 12px 14px;
    border: 1px solid var(--accent-line);
    background: var(--accent-soft);
    color: var(--accent-dark);
    font-size: 13px;
    break-inside: avoid;
  }

  .callout.tip {
    border-color: var(--tip-line);
    background: var(--tip-bg);
    color: var(--tip-ink);
  }

  .callout.note {
    border-color: var(--note-line);
    background: var(--note-bg);
    color: var(--note-ink);
  }

  .callout-title {
    font-weight: 800;
    font-size: 12px;
    text-transform: uppercase;
    letter-spacing: 0.06em;
    margin-bottom: 4px;
  }

  /* Section Bottom Navigation Links (Adobe PDF style) */
  .sec-nav {
    margin-top: 22px;
    padding-top: 12px;
    border-top: 1px solid var(--line-light);
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    justify-content: space-between;
    gap: 10px;
    font-size: 12px;
  }

  .sec-nav a {
    color: var(--accent);
    text-decoration: none;
    font-weight: 600;
  }

  .sec-nav a:hover { text-decoration: underline; }

  .sec-nav-mid {
    padding: 4px 10px;
    border-radius: 5px;
    border: 1px solid var(--line-light);
    background: var(--subtle);
    color: var(--ink-soft) !important;
  }

  .manual-footer {
    text-align: center;
    padding: 12px 0 4px;
    font-size: 12px;
    color: var(--muted);
  }

  .hidden-sec { display: none !important; }

  @media (max-width: 960px) {
    .layout { grid-template-columns: 1fr; }
    .rail { display: none; }
    .sheet { padding: 24px 20px; }
    .doc-meta, .role-strip { grid-template-columns: 1fr; }
  }

  @page {
    size: A4;
    margin: 16mm 15mm 18mm 15mm;
    @top-left {
      content: "Schola User Guide";
      font-family: "Segoe UI", Arial, sans-serif;
      font-size: 9pt;
      color: #64748B;
    }
    @top-right {
      content: "School Operations Manual";
      font-family: "Segoe UI", Arial, sans-serif;
      font-size: 9pt;
      color: #64748B;
    }
    @bottom-center {
      content: "Page " counter(page) " of " counter(pages);
      font-family: "Segoe UI", Arial, sans-serif;
      font-size: 9pt;
      color: #64748B;
    }
  }

  @media print {
    body {
      background: #FFFFFF;
      font-size: 10.5pt;
      line-height: 1.45;
    }
    .topbar, .rail { display: none !important; }
    .layout {
      max-width: none;
      margin: 0;
      padding: 0;
      display: block;
    }
    .manual { gap: 0; }
    .sheet {
      border: none;
      border-radius: 0;
      box-shadow: none;
      padding: 0;
      margin-bottom: 18px;
      page-break-after: always;
    }
    .sheet:last-of-type { page-break-after: auto; }
    .toc-sheet { page-break-after: always; }
    .hidden-sec { display: block !important; }
    a { color: var(--accent-dark); }
  }
</style>''');
  buf.writeln('</head>');
  buf.writeln('<body id="top">');

  // Top sticky utility bar
  buf.writeln('<header class="topbar">');
  buf.writeln('<div class="topbar-inner">');
  buf.writeln('<a class="brand" href="#top">');
  buf.writeln('<span class="brand-mark">S</span>');
  buf.writeln('<span><div class="brand-title">Schola User Guide</div><div class="brand-sub">${_esc(scholaUserGuideEdition)}</div></span>');
  buf.writeln('</a>');
  buf.writeln('<div class="topbar-actions">');
  buf.writeln(
    '<input id="guideSearch" class="search-box" type="search" placeholder="Search topics, roles, or steps..." oninput="filterGuide(this.value)">',
  );
  buf.writeln('<a class="btn" href="#table-of-contents">Table of Contents</a>');
  buf.writeln(
    '<button class="btn primary" type="button" onclick="window.print()">Save / Print as PDF</button>',
  );
  buf.writeln('</div>');
  buf.writeln('</div>');
  buf.writeln('</header>');

  buf.writeln('<div class="layout">');

  // Left sticky TOC navigation rail (web screen only)
  buf.writeln('<nav class="rail" aria-label="Document Navigation">');
  buf.writeln('<div class="rail-title">Contents</div>');
  buf.writeln(
    '<a class="rail-link" href="#cover"><span class="rail-num">00</span><span>Overview</span></a>',
  );
  buf.writeln(
    '<a class="rail-link" href="#table-of-contents"><span class="rail-num">--</span><span>Table of Contents</span></a>',
  );
  for (final sec in scholaUserGuideSections) {
    buf.writeln(
      '<a class="rail-link" href="#${sec.id}"><span class="rail-num">${sec.number}</span><span>${_esc(sec.title)}</span></a>',
    );
    for (final sub in sec.subsections) {
      buf.writeln(
        '<a class="rail-sub" href="#${sub.id}">${_esc(sub.title)}</a>',
      );
    }
  }
  buf.writeln('</nav>');

  // Main Manual Body
  buf.writeln('<main class="manual">');

  // Cover Sheet
  buf.writeln('<section id="cover" class="sheet cover">');
  buf.writeln('<div class="eyebrow">Schola School Portal · Official Handbook</div>');
  buf.writeln('<h1>Schola User Guide</h1>');
  buf.writeln(
    '<p class="cover-lead">A direct, practical reference for Administrators, Teachers, and Parents or Guardians. Use the clickable Table of Contents to jump to any section, or save a PDF copy with working links.</p>',
  );
  buf.writeln('<div class="doc-meta">');
  buf.writeln(
    '<div><div class="meta-label">Audience</div><div class="meta-val">Administrators, Teachers &amp; Parents</div></div>',
  );
  buf.writeln(
    '<div><div class="meta-label">Edition</div><div class="meta-val">${_esc(scholaUserGuideEdition)}</div></div>',
  );
  buf.writeln(
    '<div><div class="meta-label">Navigation</div><div class="meta-val">Linked Table of Contents &amp; Section Links</div></div>',
  );
  buf.writeln('</div>');
  buf.writeln('<div class="role-strip">');
  buf.writeln('<div class="role-card">');
  buf.writeln('<h3>For Administrators</h3>');
  buf.writeln(
    '<p>Configure subjects, classrooms, staff and parent access, bulk spreadsheets, annual rollovers, and archives.</p>',
  );
  buf.writeln('<a href="#sec-09">Go to School Setup &rarr;</a>');
  buf.writeln('</div>');
  buf.writeln('<div class="role-card">');
  buf.writeln('<h3>For Teachers</h3>');
  buf.writeln(
    '<p>Manage schemes of work, lesson plans, daily class registers, school diary notes, and assessment books.</p>',
  );
  buf.writeln('<a href="#sec-04">Go to Daily Teaching &rarr;</a>');
  buf.writeln('</div>');
  buf.writeln('<div class="role-card">');
  buf.writeln('<h3>For Parents &amp; Guardians</h3>');
  buf.writeln(
    '<p>Check school calendar dates, switch child profiles, sign off homework diaries, and print progress reports.</p>',
  );
  buf.writeln('<a href="#sec-05">Go to Child Details &rarr;</a>');
  buf.writeln('</div>');
  buf.writeln('</div>');
  buf.writeln('</section>');

  // Table of Contents Sheet
  buf.writeln('<section id="table-of-contents" class="sheet toc-sheet">');
  buf.writeln('<div class="toc-head">');
  buf.writeln('<h2>Table of Contents</h2>');
  buf.writeln('<span>Select Any Section to Jump</span>');
  buf.writeln('</div>');
  buf.writeln('<ul class="toc-list">');
  for (final sec in scholaUserGuideSections) {
    buf.writeln('<li class="toc-item">');
    buf.writeln('<div class="toc-row">');
    buf.writeln('<span class="toc-num">${sec.number}</span>');
    buf.writeln(
      '<a class="toc-link" href="#${sec.id}">${_esc(sec.title)}</a>',
    );
    buf.writeln('<span class="toc-leader"></span>');
    buf.writeln('<span class="toc-tag">${_esc(sec.audience)}</span>');
    buf.writeln('</div>');
    buf.writeln('<p class="toc-desc">${_esc(sec.summary)}</p>');
    if (sec.subsections.isNotEmpty) {
      buf.writeln('<div class="toc-subs">');
      for (final sub in sec.subsections) {
        buf.writeln(
          '<a class="toc-sublink" href="#${sub.id}">${_esc(sub.title)}</a>',
        );
      }
      buf.writeln('</div>');
    }
    buf.writeln('</li>');
  }
  buf.writeln('</ul>');
  buf.writeln('</section>');

  // All Sections
  for (var i = 0; i < scholaUserGuideSections.length; i++) {
    final sec = scholaUserGuideSections[i];
    final prev = i > 0 ? scholaUserGuideSections[i - 1] : null;
    final next = i + 1 < scholaUserGuideSections.length
        ? scholaUserGuideSections[i + 1]
        : null;

    buf.writeln(
      '<section id="${sec.id}" class="sheet guide-section" data-search="${_esc('${sec.title} ${sec.audience} ${sec.summary}'.toLowerCase())}">',
    );
    buf.writeln('<div class="sec-header">');
    buf.writeln('<div>');
    buf.writeln('<div class="sec-kicker">Section ${sec.number}</div>');
    buf.writeln('<h2>${_esc(sec.title)}</h2>');
    buf.writeln('</div>');
    buf.writeln('<span class="audience-badge">${_esc(sec.audience)}</span>');
    buf.writeln('</div>');
    buf.writeln('<p class="sec-summary">${_esc(sec.summary)}</p>');

    for (final sub in sec.subsections) {
      buf.writeln('<div id="${sub.id}" class="subsec">');
      buf.writeln('<h3>${_esc(sub.title)}</h3>');
      buf.writeln('<p>${_esc(sub.summary)}</p>');
      if (sub.steps.isNotEmpty) {
        buf.writeln('<ol class="steps">');
        for (final step in sub.steps) {
          buf.writeln('<li><span>${_esc(step)}</span></li>');
        }
        buf.writeln('</ol>');
      }
      if (sub.bullets.isNotEmpty) {
        buf.writeln('<ul class="bullets">');
        for (final b in sub.bullets) {
          final colonIdx = b.indexOf(': ');
          if (colonIdx > 0 && colonIdx < 48) {
            final head = b.substring(0, colonIdx);
            final rest = b.substring(colonIdx + 2);
            buf.writeln(
              '<li><strong>${_esc(head)}:</strong> ${_esc(rest)}</li>',
            );
          } else {
            buf.writeln('<li>${_esc(b)}</li>');
          }
        }
        buf.writeln('</ul>');
      }
      buf.writeln('</div>');
    }

    if (sec.table != null) {
      final t = sec.table!;
      buf.writeln('<div class="table-wrap">');
      if (t.caption != null) {
        buf.writeln('<div class="table-caption">${_esc(t.caption!)}</div>');
      }
      buf.writeln('<table><thead><tr>');
      for (final h in t.headers) {
        buf.writeln('<th>${_esc(h)}</th>');
      }
      buf.writeln('</tr></thead><tbody>');
      for (final row in t.rows) {
        buf.writeln('<tr>');
        for (var c = 0; c < row.length; c++) {
          final cell = _esc(row[c]);
          buf.writeln(c == 0 ? '<td><strong>$cell</strong></td>' : '<td>$cell</td>');
        }
        buf.writeln('</tr>');
      }
      buf.writeln('</tbody></table></div>');
    }

    if (sec.callout != null) {
      final co = sec.callout!;
      final cls = switch (co.tone) {
        GuideCalloutTone.tip => 'callout tip',
        GuideCalloutTone.note => 'callout note',
        GuideCalloutTone.info => 'callout',
      };
      buf.writeln('<div class="$cls">');
      buf.writeln('<div class="callout-title">${_esc(co.title)}</div>');
      buf.writeln('<div>${_esc(co.body)}</div>');
      buf.writeln('</div>');
    }

    buf.writeln('<div class="sec-nav">');
    if (prev != null) {
      buf.writeln(
        '<a href="#${prev.id}">&larr; ${prev.number}. ${_esc(prev.title)}</a>',
      );
    } else {
      buf.writeln('<a href="#cover">&larr; Cover Overview</a>');
    }
    buf.writeln(
      '<a class="sec-nav-mid" href="#table-of-contents">Back to Table of Contents</a>',
    );
    if (next != null) {
      buf.writeln(
        '<a href="#${next.id}">${next.number}. ${_esc(next.title)} &rarr;</a>',
      );
    } else {
      buf.writeln('<a href="#top">Return to Top &uarr;</a>');
    }
    buf.writeln('</div>');
    buf.writeln('</section>');
  }

  buf.writeln(
    '<footer class="manual-footer">Schola School Portal · User Guide · Use Print / Save as PDF to export with clickable links.</footer>',
  );
  buf.writeln('</main>');
  buf.writeln('</div>');

  buf.writeln('''<script>
  function filterGuide(query) {
    var q = (query || '').trim().toLowerCase();
    var sections = document.querySelectorAll('.guide-section');
    sections.forEach(function(sec) {
      if (!q) {
        sec.classList.remove('hidden-sec');
        return;
      }
      var text = (sec.innerText || '').toLowerCase();
      sec.classList.toggle('hidden-sec', text.indexOf(q) === -1);
    });
  }
</script>''');
  buf.writeln('</body>');
  buf.writeln('</html>');
  return buf.toString();
}
