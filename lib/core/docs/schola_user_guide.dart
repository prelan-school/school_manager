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
    this.pathHint,
    this.subsections = const [],
    this.table,
    this.callout,
  });

  final String id;
  final String number;
  final String title;
  final String audience;
  final String summary;
  final String? pathHint;
  final List<GuideSubsection> subsections;
  final GuideTableData? table;
  final GuideCallout? callout;
}

const String scholaUserGuideEdition =
    'Edition 2026 · Updated Layout & Operations Manual';

const List<GuideSection> scholaUserGuideSections = [
  GuideSection(
    id: 'sec-01',
    number: '01',
    title: 'Getting Started & Top Bar Layout',
    audience: 'All Users',
    pathHint: 'Top Bar · Settings Menu · Left Sidebar',
    summary:
        'Sign in securely, learn the streamlined top bar, and find every common tool in one place without duplicate menus.',
    subsections: [
      GuideSubsection(
        id: 'sec-01-signin',
        title: 'Signing In & Verifying Your Account',
        summary:
            'Your school administrator creates your account email before your first visit. Use email/password or Google to sign in.',
        steps: [
          'Open the school portal in your browser and enter your registered school email and password, or click Continue with Google.',
          'For first-time email sign-ins, open the verification email sent to your inbox, then click "I\'ve Verified — Continue" to open your dashboard.',
          'After verification, the portal keeps your session active so future visits open straight to your home workspace.',
          'If you forget your password before signing in, click "Forgot / reset password?" on the sign-in screen. Once signed in, change it anytime from Settings > Update Password.',
        ],
      ),
      GuideSubsection(
        id: 'sec-01-topbar',
        title: 'Streamlined Top Bar & Settings Menu',
        summary:
            'All global tools live once in the top bar so screens stay calm and uncluttered across desktop, tablet, and phone.',
        bullets: [
          'Sidebar Toggle & Breadcrumb: Collapse or expand the left menu from the top-left button. The active module name expands cleanly across the available width.',
          'Quick Jump (Ctrl + K / Cmd + K): Search and jump to instant Actions (Take Attendance Register, Open Weekly Timetable, Enroll / Manage Learners, Manage Teachers, Manage Classrooms, School Years & Rollover), sections, learners, or classrooms.',
          'Quick Actions (Admins & Teachers): One unified menu in the top bar for Take Register, Log Absence, 3+ Day Absences (with WhatsApp parent inquiry), and (for admins) enrolling a learner.',
          'Academic Year Switcher: Switch between Planned, Active, and Archived years at the top right to review year-specific timetables, schemes, lesson plans, and assessments.',
          'Settings Menu (Gear Icon): Houses User Guide (Web & PDF), Data Templates (admins and teachers), Light / Dark appearance toggle, Update Password, and Sign Out.',
        ],
      ),
      GuideSubsection(
        id: 'sec-01-sidebar',
        title: 'Left Navigation Groups',
        summary:
            'Menu items are grouped by daily school flow and tailored to your role.',
        bullets: [
          'Daily Operations: Home & Calendar, Timetable & Days, and Class Register.',
          'Learner Progress: Learners Directory (or My Child\'s Details for parents), School Diary, and Assessment Books.',
          'Curriculum & Lessons: Schemes of Work and Lesson Plans.',
          'Administration & Mapping (Admins): Coverage & Attribution, Classrooms & Teachers, Families & Bus Zones, School Setup, Staff & Guardian Access, and Custom Fields & Layout.',
        ],
      ),
    ],
    callout: GuideCallout(
      title: 'Where Did Templates, Guide & Theme Go?',
      body:
          'To remove clutter and duplicate buttons, User Guide (Web & PDF), Data Templates, and the Light/Dark theme switch are now centralized under the top-right Settings gear menu. The User Guide is also accessible directly from the sign-in screen.',
      tone: GuideCalloutTone.tip,
    ),
  ),
  GuideSection(
    id: 'sec-02',
    number: '02',
    title: 'Roles & What You Can See',
    audience: 'All Users',
    pathHint: 'Role-Based Access Overview',
    summary:
        'Each user sees only the workspaces, menus, and learner records appropriate for their assigned school role.',
    table: GuideTableData(
      caption: 'Workspace Access by School Role',
      headers: [
        'Workspace Area',
        'Administrator',
        'Teacher',
        'Parent / Guardian',
      ],
      rows: [
        [
          'Home & Calendar',
          'Full school events, daily alerts, and priority insights',
          'Class events, teaching checklist, and daily schedule',
          'School & child calendar events and daily summary',
        ],
        [
          'Timetable & Days',
          'Full day mapping, shared blocks, copy tools, and PDF exports',
          'Teacher Schedule showing assigned days, classes, and learning areas',
          'Linked child timetable shown inside My Child\'s Details',
        ],
        [
          'Class Register',
          'Take and review daily attendance for any class stream',
          'Record daily attendance for assigned classes',
          'Child attendance history inside My Child\'s Details',
        ],
        [
          'Learners & Reports',
          'All enrolled, graduated, and transferred cohorts (loaded on demand)',
          'Learners and reports for assigned streams',
          'Linked children only (switch via Active Child Profile)',
        ],
        [
          'Diary & Assessment Books',
          'Write notes, review sign-offs, and record or audit scores',
          'Send diary notes to assigned classes; grade assigned subjects',
          'Read diary notes, sign off homework, and view mastery',
        ],
        [
          'Schemes & Lesson Plans',
          'Manage school-wide schemes, codes, and lesson plans',
          'Manage schemes and lesson plans for assigned subjects',
          'Not shown',
        ],
        [
          'Setup, Users & Rollover',
          'Full setup, access control, custom fields, rollover, and archive',
          'Not shown',
          'Not shown',
        ],
      ],
    ),
    callout: GuideCallout(
      title: 'Parents with More Than One Child',
      body:
          'Use the Active Child Profile selector at the top of the left sidebar to switch cleanly between linked children. Teachers and parents do not self-register; ask your school administrator if your email needs to be added or updated.',
      tone: GuideCalloutTone.info,
    ),
  ),
  GuideSection(
    id: 'sec-03',
    number: '03',
    title: 'How On-Demand Loading Works',
    audience: 'All Users',
    pathHint: 'Learners · Diary · Assessments · Schemes · Lessons · Families · Setup',
    summary:
        'The portal does not dump your entire school database onto the screen when you open a page. Pick the exact class, date, subject, or year you want, then click Load.',
    subsections: [
      GuideSubsection(
        id: 'sec-03-why',
        title: 'Why Screens Wait for You to Choose First',
        summary:
            'Targeted loading keeps every page calm, responsive, and light on school laptops, tablets, and data bundles.',
        bullets: [
          'No Sudden Jitter: Opening a page loads lightweight school setup catalogs first so dropdowns are ready immediately.',
          'Exact Scopes Only: You fetch only the class stream, date, grade/subject, or exit cohort you actually need to inspect or edit.',
          'Manual Refresh: After loading a selection, the button switches to Refresh so you can pull fresh updates anytime.',
          'Parent Exception: Parents automatically see their own linked children immediately without extra clicks.',
        ],
      ),
    ],
    table: GuideTableData(
      caption: 'On-Demand Loading Map Across the Portal',
      headers: ['Page', 'Pick First', 'Button to Click'],
      rows: [
        [
          'Learners Directory',
          'Enrolled: Class / Stream. Graduated or Transferred: Exit Cohort Year (or All Years).',
          'Load Learners / Load Graduated / Load Transferred',
        ],
        [
          'School Setup > Learners',
          'Class / Stream (or All Classrooms), or Exit Year, plus optional search.',
          'Load Learners / Load Graduated / Load Transferred',
        ],
        [
          'School Diary',
          'Class / Stream and Date.',
          'Load Logs (then Refresh Logs)',
        ],
        [
          'Assessment Books',
          'Class / Stream and Subject (or Learning Area).',
          'Load Scores / Load Selected (then Refresh Scores)',
        ],
        [
          'Schemes of Work',
          'Grade and Subject.',
          'Load Schemes (then Refresh Schemes)',
        ],
        [
          'Lesson Plans',
          'Class / Stream filter.',
          'Load Plans (then Refresh)',
        ],
        [
          'Families & Bus Zones',
          'No extra filter required before loading.',
          'Load Families (then Refresh)',
        ],
      ],
    ),
    callout: GuideCallout(
      title: 'Empty Count Before Loading Is Normal',
      body:
          'Before you click Load on a scoped screen, the portal shows a "Ready to load" prompt and hides misleading (0) counts on cohort tabs until records are fetched.',
      tone: GuideCalloutTone.note,
    ),
  ),
  GuideSection(
    id: 'sec-04',
    number: '04',
    title: 'Home Dashboard & School Calendar',
    audience: 'All Users',
    pathHint: 'Daily Operations > Home & Calendar',
    summary:
        'Start the day with a focused overview, action checklist, and shared school calendar.',
    subsections: [
      GuideSubsection(
        id: 'sec-04-home',
        title: 'Daily Overview & Priority Checklist',
        summary:
            'The Home workspace adapts to your role and keeps key daily items visible without crowding the screen.',
        bullets: [
          'Summary Strip: Attendance status, active lessons, upcoming events, and mastery highlights at a glance.',
          'What Needs Attention Today: Direct links for unmarked registers, pending parent diary sign-offs, or upcoming lessons.',
          'Priority School Insights (Admins): Flags pacing gaps, class trends, and operational priorities across the school.',
          'Fast Actions: Use the Quick Actions button in the top bar (Take Register, Log Absence, 3+ Day Absences, Add Learner) from any page instead of returning to Home.',
        ],
      ),
      GuideSubsection(
        id: 'sec-04-calendar',
        title: 'Managing the School Calendar',
        summary:
            'Track term dates, exams, meetings, holidays, and sports days in one shared calendar.',
        steps: [
          'Use the category filters (All, Holiday, Exam, Meeting, Sports, Event) to focus on specific dates.',
          'Click any day cell to open the Day Events window and review event details.',
          'Administrators and Teachers can choose Add Event inside the calendar window to publish school-wide or class-specific entries.',
        ],
      ),
    ],
  ),
  GuideSection(
    id: 'sec-05',
    number: '05',
    title: 'Weekly Timetable & Day Mapping',
    audience: 'Administrators & Teachers',
    pathHint: 'Daily Operations > Timetable & Days',
    summary:
        'Map school days quickly, place lessons and shared break/assembly blocks, copy schedules across streams, and print clean PDFs.',
    subsections: [
      GuideSubsection(
        id: 'sec-05-views',
        title: 'Choosing the Right Timetable View',
        summary:
            'Switch smoothly between three structured schedule views depending on your role.',
        bullets: [
          'Single Class Schedule (Admins): Build and review one classroom stream\'s weekly periods, breaks, and teacher assignments.',
          'School Day View (Admins): Inspect how all classes line up across a mapped school day.',
          'Teacher Schedule (Admins & Teachers): Teachers open directly to their own assigned days, classes, time slots, and learning areas. Admins can inspect any teacher\'s schedule.',
        ],
      ),
      GuideSubsection(
        id: 'sec-05-setup',
        title: 'Quick First-Time Setup & Copying Schedules',
        summary:
            'Avoid manual repetition when setting up a new classroom stream or academic year.',
        steps: [
          'If a classroom has 0 active days mapped, the empty screen gives you two direct choices: click Use Standard Mon–Fri for an instant Monday-to-Friday setup, or click Choose Days to pick custom days.',
          'Use Day Mapping in the toolbar whenever you need to adjust active days or create a new class stream.',
          'Once one stream is complete (for example, Grade 1 — A), open the next stream and click Copy From... to duplicate its structure and break blocks in one click.',
          'Add Period Slot becomes active once at least one active day is mapped for the selected classroom.',
        ],
      ),
      GuideSubsection(
        id: 'sec-05-blocks',
        title: 'Teaching Periods vs. Shared Non-Teaching Blocks',
        summary:
            'Keep real school routines accurate without triggering false clash warnings.',
        bullets: [
          'Teaching Lessons: Assign a subject/learning area, teacher, time range, and room. The portal checks for teacher and room collisions automatically.',
          'Shared Non-Teaching Blocks: Add Assembly, Tea Break, Lunch, or Games across selected classes. Non-teaching blocks skip teacher and room clash warnings.',
          'Cover / Substitute Teachers: When a teacher is away, assign a substitute teacher on the slot so the matrix clearly marks coverage.',
        ],
      ),
      GuideSubsection(
        id: 'sec-05-print',
        title: 'Printing & Saving Timetable PDFs',
        summary:
            'Export crisp printable schedules for classroom walls, staff rooms, and parent handouts.',
        steps: [
          'Click Print / PDF in the top-right toolbar of the Timetable page.',
          'Choose Print Class Timetable, Print Teacher Timetable, or Print Master School Grid.',
          'In your browser print dialog, choose "Save as PDF" or select your school printer.',
        ],
      ),
    ],
  ),
  GuideSection(
    id: 'sec-06',
    number: '06',
    title: 'Daily Class Register & Attendance',
    audience: 'Administrators & Teachers',
    pathHint: 'Daily Operations > Class Register',
    summary:
        'Take morning roll call quickly with one-click defaults and keep internal uniform notes private.',
    subsections: [
      GuideSubsection(
        id: 'sec-06-steps',
        title: 'Taking & Saving the Register',
        summary:
            'Complete a full class register in seconds from any device.',
        steps: [
          'Open Class Register from the sidebar (or Quick Actions > Take Register in the top bar).',
          'Select the Classroom and Date to display that class\'s roll sheet.',
          'Use Mark All Present to start from a full class, or Same as Yesterday to copy the previous school day\'s statuses and update only exceptions.',
          'Mark individual learners as Present, Late, Absent, or Excused, and optionally tick the Uniform Check box.',
          'Review and save. You can also export that day\'s register sheet as CSV when needed.',
        ],
      ),
    ],
    callout: GuideCallout(
      title: 'Attendance Privacy',
      body:
          'Parents can view their child\'s attendance history inside My Child\'s Details. Internal staff uniform checks remain visible only to teachers and administrators.',
      tone: GuideCalloutTone.note,
    ),
  ),
  GuideSection(
    id: 'sec-07',
    number: '07',
    title: 'Learners Directory, Cohorts & Profiles',
    audience: 'All Users',
    pathHint: 'Learner Progress > Learners Directory (or My Child\'s Details)',
    summary:
        'Load enrolled, graduated, or transferred cohorts on demand, manage parent/guardian details, and print official student PDF reports.',
    subsections: [
      GuideSubsection(
        id: 'sec-07-cohorts',
        title: 'Loading Enrolled, Graduated & Transferred Cohorts',
        summary:
            'Active students persist across academic years, while exited students are safely organized by exit year.',
        steps: [
          'Open Learners Directory and choose a cohort tab: Enrolled, Graduated, or Transferred.',
          'For Enrolled, select a specific Class / Stream and click Load Learners. For Graduated or Transferred, choose a Cohort Year (or All Years) and click Load Graduated or Load Transferred.',
          'Use the search field to filter loaded learners by name or admission number, or click Refresh to pull updated records.',
          'Administrators can click Export CSV on any loaded list or Re-enroll a graduated/transferred learner back into active classes.',
        ],
      ),
      GuideSubsection(
        id: 'sec-07-profile',
        title: 'Learner Profiles, Guardian Edits & Official PDFs',
        summary:
            'Open any learner card to inspect longitudinal growth, attendance, and guardian contact details.',
        steps: [
          'Switch the profile timeframe (This Week, This Month, Full Year, or All Time) to inspect subject mastery progress, growth charts, attendance breakdown, and diary history.',
          'Click Print / PDF to generate a formatted official learner report ready for printing or saving as PDF.',
          'Administrators can edit a learner\'s profile and guardian/parent email, phone, transport zone, or enrollment status (Active, Graduated, or Transferred).',
        ],
      ),
    ],
    callout: GuideCallout(
      title: 'Graduated & Transferred History Is Always Reversible',
      body:
          'Graduated and transferred learners move into the exited learners archive with their past assessments, attendance, and diary records intact. An administrator can restore any learner back to Enrolled anytime.',
      tone: GuideCalloutTone.tip,
    ),
  ),
  GuideSection(
    id: 'sec-08',
    number: '08',
    title: 'School Diary & Guardian Sign-Off',
    audience: 'All Users',
    pathHint: 'Learner Progress > School Diary',
    summary:
        'Share daily classroom notes and homework reminders per class and date, with clear parent sign-off tracking.',
    subsections: [
      GuideSubsection(
        id: 'sec-08-load',
        title: 'Loading Logs for a Specific Class & Date',
        summary:
            'Diary logs load strictly for the class stream and date you choose.',
        steps: [
          'Open School Diary and select the Class / Stream and Date.',
          'Click Load Logs (or Refresh Logs after adding new entries) to inspect that day\'s diary messages.',
          'Filter by Pending Sign-Off vs. Signed to follow up with guardians who have not yet acknowledged a note.',
        ],
      ),
      GuideSubsection(
        id: 'sec-08-write',
        title: 'Sending Entries & Signing Off',
        summary:
            'Create individual notes or broadcast to an entire class in one step.',
        steps: [
          'Click Add Entry to log a note for one learner, or send a note to an entire class stream at once.',
          'Select a built-in CBE template to prefill competencies, core values, and reflection prompts, or enter custom text.',
          'Parents open their child\'s profile or diary feed and click Sign Off Diary to confirm they read the entry.',
        ],
      ),
    ],
  ),
  GuideSection(
    id: 'sec-09',
    number: '09',
    title: 'Assessment Books & Mastery Tracking',
    audience: 'All Users',
    pathHint: 'Learner Progress > Assessment Books',
    summary:
        'Load scores per class and subject, grade side-by-side in the Class Matrix, and print official CBE report cards.',
    subsections: [
      GuideSubsection(
        id: 'sec-09-load',
        title: 'Loading & Recording Assessments',
        summary:
            'Work cleanly one class and subject at a time without slow bulk fetches.',
        steps: [
          'Open Assessment Books and pick the Class / Stream and Subject (or Learning Area).',
          'Click Load Scores (or Load Selected in the toolbar) to fetch learners, linked scheme topics, and recorded scores for that selection.',
          'Switch tabs between Class Matrix (record an entire class side by side), Student Book (individual learner portfolio and printable CBE Report Card), Scheme Audit (check unassessed substrands), and Evaluations Log.',
          'To upload assessment sheets in bulk, open Settings > Data Templates (or Templates inside Assessment Books) for the prefilled class template.',
        ],
      ),
    ],
    table: GuideTableData(
      caption: 'CBE Mastery Scale Reference',
      headers: ['Code', 'Mastery Level', 'Score Band'],
      rows: [
        ['EE', 'Exceeding Expectations', '75% – 100%'],
        ['ME', 'Meeting Expectations', '50% – 74%'],
        ['AE', 'Approaching Expectations', '25% – 49%'],
        ['BE', 'Below Expectations', '0% – 24%'],
      ],
    ),
  ),
  GuideSection(
    id: 'sec-10',
    number: '10',
    title: 'Schemes of Work & Lesson Plans',
    audience: 'Administrators & Teachers',
    pathHint: 'Curriculum & Lessons > Schemes of Work / Lesson Plans',
    summary:
        'Plan term structures once per grade and link daily lessons directly to substrands so coverage updates automatically.',
    subsections: [
      GuideSubsection(
        id: 'sec-10-schemes',
        title: 'Working with Schemes of Work',
        summary:
            'Schemes are shared automatically across all streams belonging to the same grade.',
        steps: [
          'Open Schemes of Work, select the Grade and Subject, and click Load Schemes (then Refresh Schemes after edits).',
          'Filter by Term (Term 1, Term 2, or Term 3) and add Strands (broad topics) and Substrands (units with unique code, week range, outcomes, target lessons, resources, methods, and EE/ME/AE/BE rubric codes).',
          'To import multiple rows from a spreadsheet, download the Schemes template and Upload Field & Code Guide from Templates or Settings > Data Templates.',
        ],
      ),
      GuideSubsection(
        id: 'sec-10-lessons',
        title: 'Creating & Delivering Lesson Plans',
        summary:
            'Lesson plans inherit scheme details so teachers spend less time repeating setup fields.',
        steps: [
          'Open Lesson Plans, select the Classroom stream, and click Load Plans (or Refresh once loaded).',
          'Click New Lesson Plan (or upload via spreadsheet), then select the classroom, subject, and matching substrand. Scheme fields carry over automatically.',
          'Move each lesson from Planned to In Progress to Taught once delivered so pacing dashboards stay accurate.',
        ],
      ),
    ],
  ),
  GuideSection(
    id: 'sec-11',
    number: '11',
    title: 'Analytics, Families, Access & Custom Fields',
    audience: 'Administrators',
    pathHint: 'Administration & Mapping',
    summary:
        'Monitor curriculum pacing, connect guardian households, control user access, and extend forms with school-specific fields.',
    subsections: [
      GuideSubsection(
        id: 'sec-11-analytics',
        title: 'Coverage, Classrooms & Families',
        summary:
            'Use operational views to spot pacing gaps and support teaching teams.',
        bullets: [
          'Coverage & Attribution: Review classroom and teacher pacing, teacher workload (delivered lessons vs. logged assessments), substrand pacing, performance trends, and the year-grouped activity trail.',
          'Classrooms & Teachers: Drill into any class stream to inspect room codes, homeroom class teachers, enrollment counts, and subject coverage.',
          'Families & Bus Zones: Click Load Families to pull guardian households, manage transport catchment zones, and monitor diary sign-off rates.',
        ],
      ),
      GuideSubsection(
        id: 'sec-11-access',
        title: 'Staff & Guardian Access and Custom Fields',
        summary:
            'Manage who can enter the portal and tailor profiles to match your school records.',
        steps: [
          'Open Staff & Guardian Access to add administrator, teacher, or parent email accounts and link parents to their enrolled children.',
          'Open Custom Fields & Layout to add extra fields (such as medical notes, house/team, or transport card ID) to Learner, Teacher, or Classroom profiles.',
        ],
      ),
    ],
  ),
  GuideSection(
    id: 'sec-12',
    number: '12',
    title: 'School Setup, Data Templates & Annual Rollover',
    audience: 'Administrators',
    pathHint: 'Administration & Mapping > School Setup',
    summary:
        'Configure your core school structure, run duplicate audits, import spreadsheets cleanly, and advance classes into the next school year.',
    subsections: [
      GuideSubsection(
        id: 'sec-12-tabs',
        title: 'School Setup Readiness & Tabs',
        summary:
            'The readiness bar tracks all 5 core setup milestones and switches to a completion summary once all 5 are done. Empty counts are hidden on Archive and Saved Codes until records exist.',
        bullets: [
          'Setup Checklist: 5-step onboarding checklist plus the Check Duplicates integrity audit button for spotting duplicate codes or IDs across the school.',
          'Subjects, Classrooms & Teachers: Manage learning areas, class streams/rooms, and teaching staff assignments.',
          'Learners: Calm on-demand loading by Class / Stream (or All Classrooms) and Exit Year, with instant search by name or admission number and a 50-row initial display cap so large rosters stay smooth.',
          'Archive: Review and restore safely archived records (subjects, classrooms, teachers, learners, or home areas).',
          'School Years: Manage Planned, Active, and Archived years and run or reverse Annual Rollovers.',
          'Saved Codes: Manage reusable learning resources, assessment methods, curriculum tags, and rubric descriptors.',
        ],
      ),
      GuideSubsection(
        id: 'sec-12-templates',
        title: 'Data Templates & Safe Spreadsheet Imports',
        summary:
            'Data Templates now lives centrally under Settings > Data Templates (and inside upload screens) so you always export current school codes.',
        steps: [
          'Follow the recommended upload order: (1) Subjects, Classrooms & Teachers -> (2) Learners Roster -> (3) Schemes of Work -> (4) Lesson Plans -> (5) Assessment Scores.',
          'Open Settings > Data Templates and download the Upload Field & Code Guide (.html / PDF) alongside your CSV template.',
          'Copy exact grade labels, subject codes, classroom names, substrand codes, resource/method/rubric codes, and admission numbers into your spreadsheet before uploading.',
          'Review the built-in dry-run preview and conflict report inside the import dialog before confirming.',
        ],
      ),
      GuideSubsection(
        id: 'sec-12-rollover',
        title: 'Running & Reversing an Annual Rollover',
        summary:
            'Move every enrolled class into the next academic year safely while preserving historical cohorts.',
        steps: [
          'Open School Setup > School Years and click Run Annual Rollover.',
          'Confirm the source and target years, review promotion mappings (for example, Grade 4 to Grade 5, and final-year learners graduating to Class of YYYY).',
          'Run the rollover. If corrections are needed later, use the rollback action recorded inside School Years history.',
        ],
      ),
    ],
    callout: GuideCallout(
      title: 'Why Readiness Still Shows 5 of 5 Without Loading All Learners',
      body:
          'School Setup uses the cached learner counter for the readiness banner and checklist so you do not have to wait for hundreds of learner records to load just to open Settings or Subjects.',
      tone: GuideCalloutTone.tip,
    ),
  ),
  GuideSection(
    id: 'sec-13',
    number: '13',
    title: 'Quick Reference, Shortcuts & Troubleshooting',
    audience: 'All Users',
    pathHint: 'FAQ & Keyboard Reference',
    summary:
        'Fast answers to common questions, keyboard shortcuts, and day-to-day checks.',
    table: GuideTableData(
      caption: 'Frequently Asked Questions',
      headers: ['Question', 'Direct Answer'],
      rows: [
        [
          'How do I open Quick Jump with the keyboard?',
          'Press Ctrl + K (Windows/Linux) or Cmd + K (Mac), or click Quick Jump in the top bar. Search actions, sections, learners, or classrooms immediately.',
        ],
        [
          'Where are User Guide, Data Templates, and Dark Mode?',
          'Click the Settings gear icon in the top-right bar. All three live there to keep pages free of duplicate buttons.',
        ],
        [
          'Why is a page showing "Ready to load" instead of records right away?',
          'The portal loads large collections on demand. Choose the class stream, date, grade/subject, or exit year you want, then click Load.',
        ],
        [
          'How do I save this guide, a timetable, or a learner report as PDF?',
          'Click Save / Print PDF (or Print / PDF), then choose "Save as PDF" as the destination printer. In this guide, Table of Contents links stay clickable inside the exported PDF.',
        ],
        [
          'Why did the Google Sign-In pop-up not open?',
          'Your browser blocked pop-ups for this site. Allow pop-ups in the browser address bar and click Continue with Google again.',
        ],
        [
          'I clicked my verification email link, why am I still on the sign-in screen?',
          'Click "I\'ve Verified — Continue" on the verification card so the portal refreshes your verification state and opens your dashboard.',
        ],
        [
          'How do parents switch between two enrolled children?',
          'Open the left sidebar and select the other child from the Active Child Profile dropdown at the top.',
        ],
        [
          'What happens to past grades when a learner graduates or transfers?',
          'All assessments, attendance, and diary history stay safe under Learners Directory > Graduated (or Transferred), grouped by exit year. Admins can re-enroll them anytime.',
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

String _audienceKey(String audience) {
  final lower = audience.toLowerCase();
  if (lower == 'all users') return 'all';
  final keys = <String>['all'];
  if (lower.contains('admin')) keys.add('admin');
  if (lower.contains('teacher')) keys.add('teacher');
  if (lower.contains('parent') || lower.contains('guardian')) {
    keys.add('parent');
  }
  return keys.join(' ');
}

/// Builds a neat, Adobe-manual-style standalone Web & PDF User Guide with a
/// clickable Table of Contents, audience filter bar, desktop sidebar rail,
/// subsection jump links, Previous/Next/Back-to-TOC navigation links, and clean
/// A4 print pagination.
String buildScholaUserGuideHtml() {
  final buf = StringBuffer();
  buf.writeln('<!DOCTYPE html>');
  buf.writeln('<html lang="en">');
  buf.writeln('<head>');
  buf.writeln('<meta charset="UTF-8">');
  buf.writeln(
    '<meta name="viewport" content="width=device-width, initial-scale=1.0">',
  );
  buf.writeln('<title>School Portal User Guide</title>');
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
    scroll-padding-top: 76px;
  }

  body {
    margin: 0;
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif;
    background: var(--bg);
    color: var(--ink);
    line-height: 1.55;
    font-size: 14px;
  }

  a { color: var(--accent); text-decoration: none; }
  a:hover { text-decoration: underline; }

  .topbar {
    position: sticky;
    top: 0;
    z-index: 40;
    background: rgba(255, 255, 255, 0.96);
    backdrop-filter: blur(8px);
    border-bottom: 1px solid var(--line-light);
  }
  .topbar-inner {
    max-width: 1280px;
    margin: 0 auto;
    padding: 12px 20px;
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 14px;
    flex-wrap: wrap;
  }
  .brand {
    display: flex;
    align-items: center;
    gap: 10px;
    color: var(--ink);
    text-decoration: none;
  }
  .brand-mark {
    width: 34px;
    height: 34px;
    border-radius: 9px;
    background: #0F172A;
    color: #FFFFFF;
    display: grid;
    place-items: center;
    font-weight: 800;
    font-size: 16px;
  }
  .brand-title { font-weight: 800; font-size: 15px; letter-spacing: -0.02em; }
  .brand-sub { font-size: 11px; color: var(--muted); }

  .topbar-actions {
    display: flex;
    align-items: center;
    gap: 8px;
    flex-wrap: wrap;
  }
  .search-box {
    width: 240px;
    padding: 7px 11px;
    border: 1px solid var(--line);
    border-radius: 8px;
    font-size: 13px;
    background: var(--paper);
    color: var(--ink);
  }
  .search-box:focus {
    outline: 2px solid var(--accent-line);
    border-color: var(--accent);
  }
  .btn {
    padding: 7px 13px;
    border-radius: 8px;
    border: 1px solid var(--line);
    background: var(--paper);
    color: var(--ink);
    font-size: 12.5px;
    font-weight: 600;
    cursor: pointer;
    display: inline-flex;
    align-items: center;
    gap: 6px;
    text-decoration: none;
  }
  .btn:hover { background: var(--subtle); text-decoration: none; }
  .btn.primary {
    background: var(--accent);
    border-color: var(--accent);
    color: #FFFFFF;
  }
  .btn.primary:hover { background: var(--accent-dark); }

  .layout {
    max-width: 1280px;
    margin: 0 auto;
    padding: 24px 20px 60px;
    display: grid;
    grid-template-columns: 270px minmax(0, 1fr);
    gap: 24px;
    align-items: start;
  }

  .rail {
    position: sticky;
    top: 76px;
    max-height: calc(100vh - 96px);
    overflow-y: auto;
    background: var(--paper);
    border: 1px solid var(--line-light);
    border-radius: 14px;
    padding: 14px 12px;
  }
  .rail-title {
    font-size: 11px;
    font-weight: 800;
    text-transform: uppercase;
    letter-spacing: 0.08em;
    color: var(--muted);
    padding: 2px 8px 8px;
  }
  .role-filters {
    display: flex;
    flex-wrap: wrap;
    gap: 5px;
    padding: 0 4px 10px;
    border-bottom: 1px solid var(--line-light);
    margin-bottom: 8px;
  }
  .filter-chip {
    border: 1px solid var(--line);
    background: var(--subtle);
    color: var(--ink-soft);
    border-radius: 6px;
    padding: 4px 8px;
    font-size: 11px;
    font-weight: 700;
    cursor: pointer;
  }
  .filter-chip.active {
    background: var(--accent-soft);
    border-color: var(--accent-line);
    color: var(--accent-dark);
  }
  .rail-link {
    display: flex;
    align-items: baseline;
    gap: 8px;
    padding: 6px 8px;
    border-radius: 7px;
    font-size: 12.5px;
    font-weight: 600;
    color: var(--ink-soft);
    text-decoration: none;
  }
  .rail-link:hover { background: var(--accent-soft); color: var(--accent-dark); text-decoration: none; }
  .rail-num {
    font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace;
    font-size: 11px;
    color: var(--muted);
    min-width: 20px;
  }
  .rail-sub {
    display: block;
    padding: 3px 8px 3px 36px;
    font-size: 11.5px;
    color: var(--muted);
    text-decoration: none;
    border-radius: 6px;
  }
  .rail-sub:hover { color: var(--accent); background: var(--subtle); text-decoration: none; }

  .manual { min-width: 0; }

  .sheet {
    background: var(--paper);
    border: 1px solid var(--line-light);
    border-radius: 16px;
    padding: 34px 38px;
    margin-bottom: 22px;
    box-shadow: 0 1px 2px rgba(15, 23, 42, 0.04);
  }

  .cover {
    background: linear-gradient(155deg, #0F172A 0%, #1E293B 62%, #1E3A8A 100%);
    color: #FFFFFF;
    border: none;
    padding: 46px 42px;
  }
  .eyebrow {
    font-size: 11px;
    font-weight: 700;
    letter-spacing: 0.14em;
    text-transform: uppercase;
    color: #93C5FD;
    margin-bottom: 14px;
  }
  .cover h1 {
    margin: 0 0 12px;
    font-size: 38px;
    line-height: 1.12;
    letter-spacing: -0.03em;
  }
  .cover-lead {
    margin: 0 0 26px;
    font-size: 16px;
    line-height: 1.55;
    color: #E2E8F0;
    max-width: 640px;
  }
  .doc-meta {
    display: grid;
    grid-template-columns: repeat(3, minmax(0, 1fr));
    gap: 14px;
    padding-top: 20px;
    border-top: 1px solid rgba(255, 255, 255, 0.18);
  }
  .meta-label {
    font-size: 10.5px;
    text-transform: uppercase;
    letter-spacing: 0.09em;
    color: #94A3B8;
    margin-bottom: 3px;
  }
  .meta-val { font-size: 13px; font-weight: 600; color: #F8FAFC; }

  .role-strip {
    margin-top: 24px;
    display: grid;
    grid-template-columns: repeat(3, minmax(0, 1fr));
    gap: 12px;
  }
  .role-card {
    background: rgba(255, 255, 255, 0.08);
    border: 1px solid rgba(255, 255, 255, 0.16);
    border-radius: 10px;
    padding: 14px;
  }
  .role-card h3 { margin: 0 0 4px; font-size: 13px; color: #FFFFFF; }
  .role-card p { margin: 0 0 8px; font-size: 12px; color: #CBD5E1; }
  .role-card a { font-size: 12px; font-weight: 700; color: #93C5FD; }

  .toc-head {
    display: flex;
    align-items: baseline;
    justify-content: space-between;
    border-bottom: 2px solid var(--ink);
    padding-bottom: 10px;
    margin-bottom: 18px;
  }
  .toc-head h2 { margin: 0; font-size: 22px; letter-spacing: -0.02em; }
  .toc-head span { font-size: 12px; color: var(--muted); font-weight: 600; text-transform: uppercase; letter-spacing: 0.06em; }

  .toc-list { list-style: none; padding: 0; margin: 0; }
  .toc-item { padding: 12px 0; border-bottom: 1px dashed var(--line); }
  .toc-item:last-child { border-bottom: none; }
  .toc-row { display: flex; align-items: baseline; gap: 10px; }
  .toc-num {
    font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace;
    font-size: 12.5px;
    font-weight: 700;
    color: var(--accent);
    min-width: 26px;
  }
  .toc-link { font-size: 15px; font-weight: 700; color: var(--ink); }
  .toc-leader {
    flex: 1;
    border-bottom: 1px dotted var(--line);
    transform: translateY(-3px);
    min-width: 20px;
  }
  .toc-tag {
    font-size: 11px;
    font-weight: 600;
    color: var(--muted);
    background: var(--subtle);
    border: 1px solid var(--line-light);
    padding: 2px 8px;
    border-radius: 6px;
    white-space: nowrap;
  }
  .toc-desc { margin: 4px 0 0 36px; font-size: 12.5px; color: var(--muted); }
  .toc-subs {
    margin: 7px 0 0 36px;
    display: flex;
    flex-wrap: wrap;
    gap: 6px;
  }
  .toc-sublink {
    font-size: 11.5px;
    color: var(--ink-soft);
    background: var(--subtle);
    border: 1px solid var(--line-light);
    border-radius: 6px;
    padding: 2px 8px;
  }
  .toc-sublink:hover { border-color: var(--accent-line); color: var(--accent-dark); text-decoration: none; }

  .sec-header {
    display: flex;
    align-items: flex-start;
    justify-content: space-between;
    gap: 14px;
    border-bottom: 2px solid var(--ink);
    padding-bottom: 12px;
    margin-bottom: 12px;
  }
  .sec-kicker {
    font-size: 11px;
    font-weight: 800;
    letter-spacing: 0.1em;
    text-transform: uppercase;
    color: var(--accent);
    margin-bottom: 4px;
  }
  .sec-header h2 {
    margin: 0;
    font-size: 23px;
    line-height: 1.22;
    letter-spacing: -0.02em;
  }
  .path-hint {
    margin-top: 6px;
    font-size: 12px;
    font-weight: 600;
    color: var(--muted);
  }
  .audience-badge {
    font-size: 11.5px;
    font-weight: 700;
    color: var(--accent-dark);
    background: var(--accent-soft);
    border: 1px solid var(--accent-line);
    border-radius: 6px;
    padding: 4px 10px;
    white-space: nowrap;
  }
  .sec-summary {
    margin: 0 0 14px;
    font-size: 14.5px;
    color: var(--ink-soft);
  }
  .jump-bar {
    display: flex;
    flex-wrap: wrap;
    gap: 6px;
    margin-bottom: 18px;
  }
  .jump-chip {
    font-size: 11.5px;
    font-weight: 600;
    padding: 4px 9px;
    border-radius: 6px;
    background: var(--subtle);
    border: 1px solid var(--line-light);
    color: var(--ink-soft);
  }
  .jump-chip:hover {
    background: var(--accent-soft);
    border-color: var(--accent-line);
    color: var(--accent-dark);
    text-decoration: none;
  }

  .subsec {
    margin-top: 18px;
    padding-top: 16px;
    border-top: 1px solid var(--line-light);
    break-inside: avoid;
  }
  .subsec h3 {
    margin: 0 0 5px;
    font-size: 16px;
    color: var(--ink);
  }
  .subsec > p {
    margin: 0 0 10px;
    font-size: 13.5px;
    color: var(--muted);
  }

  ol.steps {
    list-style: none;
    counter-reset: step;
    padding: 0;
    margin: 10px 0 0;
  }
  ol.steps li {
    counter-increment: step;
    display: flex;
    gap: 11px;
    align-items: flex-start;
    padding: 9px 12px;
    margin-bottom: 7px;
    border: 1px solid var(--line-light);
    background: var(--subtle);
    border-radius: 8px;
    font-size: 13.5px;
    color: var(--ink);
  }
  ol.steps li::before {
    content: counter(step);
    min-width: 22px;
    height: 22px;
    border-radius: 5px;
    background: var(--ink);
    color: #FFFFFF;
    font-size: 11.5px;
    font-weight: 700;
    display: grid;
    place-items: center;
    margin-top: 1px;
  }

  ul.bullets {
    margin: 8px 0 0;
    padding-left: 18px;
  }
  ul.bullets li {
    margin-bottom: 7px;
    font-size: 13.5px;
    color: var(--ink-soft);
  }
  ul.bullets strong { color: var(--ink); }

  .table-wrap {
    margin-top: 16px;
    overflow-x: auto;
    border: 1px solid var(--line-light);
    border-radius: 10px;
    break-inside: avoid;
  }
  .table-caption {
    font-size: 11.5px;
    font-weight: 700;
    text-transform: uppercase;
    letter-spacing: 0.06em;
    color: var(--muted);
    background: var(--subtle);
    padding: 9px 13px;
    border-bottom: 1px solid var(--line-light);
  }
  table { width: 100%; border-collapse: collapse; font-size: 13px; }
  th, td {
    padding: 10px 13px;
    text-align: left;
    vertical-align: top;
    border-bottom: 1px solid var(--line-light);
  }
  th {
    font-size: 12px;
    font-weight: 700;
    color: var(--ink);
    background: #F8FAFC;
  }
  tr:last-child td { border-bottom: none; }

  .callout {
    margin-top: 18px;
    padding: 13px 16px;
    border-radius: 10px;
    border: 1px solid var(--accent-line);
    background: var(--accent-soft);
    color: var(--accent-dark);
    font-size: 13px;
    break-inside: avoid;
  }
  .callout.tip {
    background: var(--tip-bg);
    border-color: var(--tip-line);
    color: var(--tip-ink);
  }
  .callout.note {
    background: var(--note-bg);
    border-color: var(--note-line);
    color: var(--note-ink);
  }
  .callout-title {
    font-weight: 800;
    font-size: 11.5px;
    text-transform: uppercase;
    letter-spacing: 0.06em;
    margin-bottom: 4px;
  }

  .sec-nav {
    margin-top: 22px;
    padding-top: 13px;
    border-top: 1px solid var(--line-light);
    display: flex;
    justify-content: space-between;
    align-items: center;
    gap: 10px;
    flex-wrap: wrap;
    font-size: 12.5px;
    font-weight: 600;
  }
  .sec-nav-mid { color: var(--muted); }

  .manual-footer {
    text-align: center;
    font-size: 12px;
    color: var(--muted);
    padding: 10px 0 4px;
  }

  .hidden-sec { display: none !important; }

  @media (max-width: 960px) {
    .layout { grid-template-columns: 1fr; padding: 16px 12px 40px; }
    .rail { position: static; max-height: none; }
    .sheet { padding: 24px 20px; }
    .cover { padding: 32px 24px; }
    .cover h1 { font-size: 30px; }
    .doc-meta, .role-strip { grid-template-columns: 1fr; }
    .toc-leader { display: none; }
    .toc-row { flex-wrap: wrap; }
  }

  @page {
    size: A4;
    margin: 14mm 14mm 16mm 14mm;
    @bottom-left {
      content: "School Portal User Guide";
      font-size: 9px;
      color: #64748B;
    }
    @bottom-right {
      content: "Page " counter(page) " of " counter(pages);
      font-size: 9px;
      color: #64748B;
    }
  }

  @media print {
    body { background: #FFFFFF; font-size: 12px; }
    .topbar, .rail, .sec-nav, .jump-bar, .role-filters { display: none !important; }
    .layout { display: block; padding: 0; max-width: none; }
    .cover {
      background: #0F172A !important;
      -webkit-print-color-adjust: exact;
      print-color-adjust: exact;
      page-break-after: always;
    }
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

  // Sticky utility bar
  buf.writeln('<header class="topbar">');
  buf.writeln('<div class="topbar-inner">');
  buf.writeln('<a class="brand" href="#top">');
  buf.writeln('<span class="brand-mark">S</span>');
  buf.writeln(
    '<span><div class="brand-title">User Guide</div><div class="brand-sub">${_esc(scholaUserGuideEdition)}</div></span>',
  );
  buf.writeln('</a>');
  buf.writeln('<div class="topbar-actions">');
  buf.writeln(
    '<input id="guideSearch" class="search-box" type="search" placeholder="Search steps, pages, or roles..." oninput="applyGuideFilters()">',
  );
  buf.writeln('<a class="btn" href="#table-of-contents">Contents</a>');
  buf.writeln(
    '<button class="btn primary" type="button" onclick="window.print()">Save / Print as PDF</button>',
  );
  buf.writeln('</div>');
  buf.writeln('</div>');
  buf.writeln('</header>');

  buf.writeln('<div class="layout">');

  // Left sticky navigation rail
  buf.writeln('<nav class="rail" aria-label="Document Navigation">');
  buf.writeln('<div class="rail-title">Filter by Role</div>');
  buf.writeln('<div class="role-filters">');
  buf.writeln(
    '<button type="button" class="filter-chip active" data-role="all" onclick="setRoleFilter(\'all\', this)">All</button>',
  );
  buf.writeln(
    '<button type="button" class="filter-chip" data-role="admin" onclick="setRoleFilter(\'admin\', this)">Admins</button>',
  );
  buf.writeln(
    '<button type="button" class="filter-chip" data-role="teacher" onclick="setRoleFilter(\'teacher\', this)">Teachers</button>',
  );
  buf.writeln(
    '<button type="button" class="filter-chip" data-role="parent" onclick="setRoleFilter(\'parent\', this)">Parents</button>',
  );
  buf.writeln('</div>');
  buf.writeln('<div class="rail-title">Contents</div>');
  buf.writeln(
    '<a class="rail-link" href="#cover"><span class="rail-num">00</span><span>Overview</span></a>',
  );
  buf.writeln(
    '<a class="rail-link" href="#table-of-contents"><span class="rail-num">--</span><span>Table of Contents</span></a>',
  );
  for (final sec in scholaUserGuideSections) {
    final roleAttr = _audienceKey(sec.audience);
    buf.writeln(
      '<a class="rail-link guide-rail-item" data-roles="$roleAttr" href="#${sec.id}"><span class="rail-num">${sec.number}</span><span>${_esc(sec.title)}</span></a>',
    );
    for (final sub in sec.subsections) {
      buf.writeln(
        '<a class="rail-sub guide-rail-item" data-roles="$roleAttr" href="#${sub.id}">${_esc(sub.title)}</a>',
      );
    }
  }
  buf.writeln('</nav>');

  // Main Manual Body
  buf.writeln('<main class="manual">');

  // Cover Sheet
  buf.writeln('<section id="cover" class="sheet cover">');
  buf.writeln(
    '<div class="eyebrow">School Portal · Official Handbook</div>',
  );
  buf.writeln('<h1>User Guide</h1>');
  buf.writeln(
    '<p class="cover-lead">A step-by-step handbook aligned with the latest streamlined top bar, Settings menu, on-demand loading, and timetable tools. Jump straight to any section below or save a clickable PDF copy.</p>',
  );
  buf.writeln('<div class="doc-meta">');
  buf.writeln(
    '<div><div class="meta-label">Audience</div><div class="meta-val">Administrators, Teachers &amp; Parents</div></div>',
  );
  buf.writeln(
    '<div><div class="meta-label">Edition</div><div class="meta-val">${_esc(scholaUserGuideEdition)}</div></div>',
  );
  buf.writeln(
    '<div><div class="meta-label">Chapters</div><div class="meta-val">${scholaUserGuideSections.length} Structured Chapters</div></div>',
  );
  buf.writeln('</div>');
  buf.writeln('<div class="role-strip">');
  buf.writeln('<div class="role-card">');
  buf.writeln('<h3>For Administrators</h3>');
  buf.writeln(
    '<p>Configure setup tabs, Settings &gt; Data Templates, duplicate checks, access roles, and annual rollovers.</p>',
  );
  buf.writeln('<a href="#sec-12">Go to School Setup &rarr;</a>');
  buf.writeln('</div>');
  buf.writeln('<div class="role-card">');
  buf.writeln('<h3>For Teachers</h3>');
  buf.writeln(
    '<p>View Teacher Schedule, take attendance, load diary logs by date, grade assessment books, and plan lessons.</p>',
  );
  buf.writeln('<a href="#sec-05">Go to Timetable &rarr;</a>');
  buf.writeln('</div>');
  buf.writeln('<div class="role-card">');
  buf.writeln('<h3>For Parents &amp; Guardians</h3>');
  buf.writeln(
    '<p>Check school dates, switch linked children, sign off daily diaries, and print learner reports.</p>',
  );
  buf.writeln('<a href="#sec-07">Go to Child Details &rarr;</a>');
  buf.writeln('</div>');
  buf.writeln('</div>');
  buf.writeln('</section>');

  // Table of Contents Sheet
  buf.writeln('<section id="table-of-contents" class="sheet toc-sheet">');
  buf.writeln('<div class="toc-head">');
  buf.writeln('<h2>Table of Contents</h2>');
  buf.writeln('<span>Select Any Chapter to Jump</span>');
  buf.writeln('</div>');
  buf.writeln('<ul class="toc-list">');
  for (final sec in scholaUserGuideSections) {
    final roleAttr = _audienceKey(sec.audience);
    buf.writeln('<li class="toc-item guide-toc-item" data-roles="$roleAttr">');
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
    final roleAttr = _audienceKey(sec.audience);

    buf.writeln(
      '<section id="${sec.id}" class="sheet guide-section" data-roles="$roleAttr">',
    );
    buf.writeln('<div class="sec-header">');
    buf.writeln('<div>');
    buf.writeln('<div class="sec-kicker">Section ${sec.number}</div>');
    buf.writeln('<h2>${_esc(sec.title)}</h2>');
    if (sec.pathHint != null && sec.pathHint!.isNotEmpty) {
      buf.writeln(
        '<div class="path-hint">Where to find it: ${_esc(sec.pathHint!)}</div>',
      );
    }
    buf.writeln('</div>');
    buf.writeln('<span class="audience-badge">${_esc(sec.audience)}</span>');
    buf.writeln('</div>');
    buf.writeln('<p class="sec-summary">${_esc(sec.summary)}</p>');

    if (sec.subsections.length > 1) {
      buf.writeln('<div class="jump-bar">');
      for (final sub in sec.subsections) {
        buf.writeln(
          '<a class="jump-chip" href="#${sub.id}">${_esc(sub.title)}</a>',
        );
      }
      buf.writeln('</div>');
    }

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
          buf.writeln(
            c == 0 ? '<td><strong>$cell</strong></td>' : '<td>$cell</td>',
          );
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
    '<footer class="manual-footer">School Portal · User Guide · Use Save / Print as PDF to export with clickable links.</footer>',
  );
  buf.writeln('</main>');
  buf.writeln('</div>');

  buf.writeln('''<script>
  var activeRole = 'all';
  function setRoleFilter(role, btn) {
    activeRole = role;
    document.querySelectorAll('.filter-chip').forEach(function(el) {
      el.classList.toggle('active', el === btn);
    });
    applyGuideFilters();
  }
  function roleMatches(el) {
    if (activeRole === 'all') return true;
    var roles = (el.getAttribute('data-roles') || 'all').split(' ');
    return roles.indexOf(activeRole) !== -1;
  }
  function applyGuideFilters() {
    var input = document.getElementById('guideSearch');
    var q = (input ? input.value : '').trim().toLowerCase();
    document.querySelectorAll('.guide-section').forEach(function(sec) {
      var text = (sec.innerText || '').toLowerCase();
      var show = roleMatches(sec) && (!q || text.indexOf(q) !== -1);
      sec.classList.toggle('hidden-sec', !show);
    });
    document.querySelectorAll('.guide-toc-item').forEach(function(item) {
      var text = (item.innerText || '').toLowerCase();
      var show = roleMatches(item) && (!q || text.indexOf(q) !== -1);
      item.classList.toggle('hidden-sec', !show);
    });
    document.querySelectorAll('.guide-rail-item').forEach(function(item) {
      item.classList.toggle('hidden-sec', !roleMatches(item));
    });
  }
</script>''');
  buf.writeln('</body>');
  buf.writeln('</html>');
  return buf.toString();
}
