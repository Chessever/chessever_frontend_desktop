/// Native builds have no page to reload; they update through the installer.
void reloadPage() {}

bool get pageHidden => false;

void onPageShown(void Function() callback) {}
