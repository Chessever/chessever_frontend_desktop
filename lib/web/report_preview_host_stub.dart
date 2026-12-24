import 'dart:io';

/// Whether a second of engine work goes unnoticed here.
bool reportPreviewEngineAllowed() => Platform.numberOfProcessors >= 4;

/// The switch without a build exists on the website only.
Future<bool> reportPreviewSwitchedOff() async => false;
