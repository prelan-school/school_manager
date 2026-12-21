import 'package:material_ui/material_ui.dart';
import '../../../../app/app_theme.dart';
import '../../domain/assessment_entry.dart';

Color assessmentMasteryBg(ScholaPalette p, MasteryLevel m) {
  switch (m) {
    case MasteryLevel.exceeding:
      return p.successSoftBg;
    case MasteryLevel.meeting:
      return p.primarySoftBg;
    case MasteryLevel.approaching:
      return p.warningSoftBg;
    case MasteryLevel.developing:
      return p.dangerSoftBg;
  }
}

Color assessmentMasteryFg(ScholaPalette p, MasteryLevel m) {
  switch (m) {
    case MasteryLevel.exceeding:
      return p.success;
    case MasteryLevel.meeting:
      return p.primary;
    case MasteryLevel.approaching:
      return p.warning;
    case MasteryLevel.developing:
      return p.danger;
  }
}

Color assessmentMasteryBorder(ScholaPalette p, MasteryLevel m) {
  switch (m) {
    case MasteryLevel.exceeding:
      return p.successBorder;
    case MasteryLevel.meeting:
      return p.primarySoftBorder;
    case MasteryLevel.approaching:
      return p.warningBorder;
    case MasteryLevel.developing:
      return p.dangerBorder;
  }
}

Color assessmentMasterySolid(MasteryLevel m) {
  switch (m) {
    case MasteryLevel.exceeding:
      return const Color(0xFF059669);
    case MasteryLevel.meeting:
      return const Color(0xFF2563EB);
    case MasteryLevel.approaching:
      return const Color(0xFFD97706);
    case MasteryLevel.developing:
      return const Color(0xFFE11D48);
  }
}
