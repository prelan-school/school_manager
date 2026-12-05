import 'dart:ui' show PlatformDispatcher;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../platform/web_io.dart';

enum Lang { en, sw }

const String _storageKey = 'schola_lang_v1';

/// Swahili translations keyed by the exact English source string. Anything
/// missing falls back to English. Keep in sync with src/i18n/dictionary.ts.
const Map<String, String> swTranslations = {
  'Sign Out': 'Toka',
  'Switch language': 'Badili lugha',
  'School Events & Calendar': 'Matukio ya Shule na Kalenda',
  "My Child's Details": 'Maelezo ya Mtoto Wangu',
  'School Events': 'Matukio ya Shule',
  'Child Details': 'Maelezo ya Mtoto',
  'My Children': 'Watoto Wangu',
  'Sign Off': 'Saini',
  'Signed': 'Imesainiwa',
  'Saving...': 'Inahifadhi...',
  'Diary signed off.': 'Shajara imesainiwa.',
  'Diary sign-off reopened.': 'Usaini wa shajara umefunguliwa tena.',
  'Export Report': 'Hamisha Ripoti',
  // Sign-in page
  'Sign In to Your Account': 'Ingia kwenye Akaunti Yako',
  'Reset Your Password': 'Weka Upya Nenosiri Lako',
  'For registered administrators, teachers, and parents.':
      'Kwa wasimamizi, walimu na wazazi waliosajiliwa.',
  'Request a Firebase password reset link for your registered email.':
      'Omba kiungo cha kuweka upya nenosiri kwa barua pepe yako uliyosajili.',
  'Email Address *': 'Barua Pepe *',
  'Password *': 'Nenosiri *',
  'Enter password': 'Weka nenosiri',
  'Show password': 'Onyesha nenosiri',
  'Hide password': 'Ficha nenosiri',
  'Back to Sign In': 'Rudi kwenye Kuingia',
  'Please wait...': 'Tafadhali subiri...',
  'Send Reset Link': 'Tuma Kiungo cha Kuweka Upya',
  'Sign In': 'Ingia',
  'Continue with Google': 'Endelea na Google',
  'Forgot / reset password?': 'Umesahau / weka upya nenosiri?',
  'Print / Save as PDF': 'Chapisha / Hifadhi kama PDF',
};

String translate(Lang lang, String en) =>
    lang == Lang.en ? en : (swTranslations[en] ?? en);

String formatChildCount(Lang lang, int n) {
  if (lang == Lang.sw) return n == 1 ? 'mtoto 1' : 'watoto $n';
  return '$n child${n == 1 ? '' : 'ren'}';
}

class LangNotifier extends Notifier<Lang> {
  @override
  Lang build() {
    final saved = readLocal(_storageKey);
    if (saved != null) return saved == 'sw' ? Lang.sw : Lang.en;
    return PlatformDispatcher.instance.locale.languageCode == 'sw'
        ? Lang.sw
        : Lang.en;
  }

  void set(Lang lang) {
    state = lang;
    writeLocal(_storageKey, lang.name);
  }

  void toggle() => set(state == Lang.en ? Lang.sw : Lang.en);
}

final langProvider = NotifierProvider<LangNotifier, Lang>(LangNotifier.new);
