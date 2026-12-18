/// Shared metrics for the desktop shell's top chrome.
///
/// The tab strip (`DesktopTabBar`) and the sidebar header band both stand
/// this tall. Sharing one constant keeps their bottom borders collinear so
/// the 1px divider reads as a single continuous horizontal seam running the
/// full window width — meeting the sidebar's vertical right edge in a clean
/// corner junction instead of stepping down where the two bars meet.
const double kDesktopChromeBarHeight = 46;

/// Edge of the square sidebar toggle button.
const double kDesktopSidebarToggleSize = 40;

/// Space between the collapsed rail and the toggle the tab strip draws when
/// the macOS traffic lights take the collapsed rail's header. The expanded
/// macOS sidebar puts its toggle at the same x, so it never moves.
const double kDesktopSidebarStripToggleInset = 6;
