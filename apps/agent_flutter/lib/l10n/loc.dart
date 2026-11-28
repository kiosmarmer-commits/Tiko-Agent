import 'package:flutter/material.dart';

import 'generated/app_localizations.dart';

/// Resolve [AppLocalizations] untuk [context]; fallback ke locale template
/// (Indonesia) bila belum ada delegates — menjaga test tanpa MaterialApp
/// localization tetap merender bahasa default.
AppLocalizations locOf(BuildContext context) =>
    AppLocalizations.of(context) ??
    lookupAppLocalizations(const Locale('id'));
