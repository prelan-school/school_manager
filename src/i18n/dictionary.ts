export type Lang = 'en' | 'sw';

export const SUPPORTED_LANGS: { code: Lang; label: string; name: string }[] = [
  { code: 'en', label: 'EN', name: 'English' },
  { code: 'sw', label: 'SW', name: 'Kiswahili' },
];

/**
 * Swahili translations keyed by the exact English source string.
 * Anything missing falls back to English, so partial coverage never breaks the UI.
 * Parent-portal wording first; extend module by module.
 */
export const SW: Record<string, string> = {
  // Top bar
  'Primary navigation': 'Urambazaji mkuu',
  'Toggle dark mode': 'Badili hali ya giza',
  'Switch to Light Mode': 'Badili kwenda hali ya mwanga',
  'Switch to Dark Mode': 'Badili kwenda hali ya giza',
  'Toggle fullscreen': 'Badili skrini nzima',
  'Exit Fullscreen': 'Toka kwenye skrini nzima',
  'Enter Fullscreen': 'Ingia skrini nzima',
  'Sign Out': 'Toka',
  'Sign out of portal': 'Toka kwenye tovuti',
  'Switch language': 'Badili lugha',
  // Parent portal chrome
  'Parent portal views': 'Sehemu za tovuti ya mzazi',
  'Mobile quick navigation': 'Urambazaji wa haraka wa simu',
  'School Events & Calendar': 'Matukio ya Shule na Kalenda',
  "My Child's Details": 'Maelezo ya Mtoto Wangu',
  'School Events': 'Matukio ya Shule',
  'Child Details': 'Maelezo ya Mtoto',
  Guardian: 'Mlezi',
  'Viewing Child Details': 'Unatazama Maelezo ya Mtoto',
  'Switch child:': 'Badilisha mtoto:',
  'Loading…': 'Inapakia…',
  // Parent diary
  'Acknowledged by Parent': 'Imethibitishwa na Mzazi',
  'Acknowledge Entry': 'Thibitisha Ingizo',
  'Updating diary sign-off...': 'Inasasisha usaini wa shajara...',
  'Diary signed off': 'Shajara imesainiwa',
  'Diary sign-off cleared': 'Usaini wa shajara umeondolewa',
  'Homework: ': 'Kazi ya Nyumbani: ',
  'Teacher Note: ': 'Maelezo ya Mwalimu: ',
  'CSL Community / Home Activity: ': 'Shughuli ya Jamii (CSL) / Nyumbani: ',
  'Guardian PE&E Reflection: ': 'Tafakari ya Mlezi (PE&E): ',
  'Add an optional guardian note/observation before signing...':
    'Ongeza maelezo/uchunguzi wa mlezi (si lazima) kabla ya kusaini...',
};

export function translate(lang: Lang, en: string): string {
  if (lang === 'en') return en;
  return SW[en] ?? en;
}

export function formatChildCount(lang: Lang, n: number): string {
  if (lang === 'sw') return n === 1 ? 'mtoto 1' : `watoto ${n}`;
  return `${n} child${n === 1 ? '' : 'ren'}`;
}

export function normalizeLang(value: unknown): Lang {
  return value === 'sw' ? 'sw' : 'en';
}
