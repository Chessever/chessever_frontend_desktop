bool isDismissed() => false;

void saveDismissal() {}

void bindStrip(
  Object element, {
  required void Function() dismiss,
  required bool Function(String href) openInApp,
}) {}

void setCovered(Object element, bool covered) {}

/// Installed apps carry no page to read the switch from.
bool seasonSwitchOn() => true;
