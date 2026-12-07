/// P3-1's English catalogue keys, in catalogue order: the wellbeing
/// disclaimer in You → About — its title, body and consultation statement.
/// They follow G-01's three Welcome keys, and nothing follows them.
const p31DisclaimerKeys = <String>[
  'youAboutWellbeingTitle',
  'youAboutWellbeingBody',
  'youAboutWellbeingConsult',
];

/// Their English, approved verbatim by the founder (P3-1, 2026-12-06).
/// Written out here, independently of `app_en.arb`, so a test can hold the
/// catalogue to it.
const p31DisclaimerEnglish = <String, String>{
  'youAboutWellbeingTitle': 'About your wellbeing',
  'youAboutWellbeingBody':
      'THIRTY is designed for everyday wellbeing for adults aged 18 and '
      'over. It is not a medical device and does not diagnose, treat, cure '
      'or prevent any medical condition.',
  'youAboutWellbeingConsult':
      'For medical advice, diagnosis or treatment, please consult a '
      'qualified healthcare professional.',
};
