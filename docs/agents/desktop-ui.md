# Desktop UI

## forui chrome

- In `lib/desktop/`, do not use Material `Tooltip`, `PopupMenuButton`, `showDialog`, `DropdownButton`, `BottomSheet`, `IconButton`, `TextButton` or `InkWell` for chrome. Material `Tooltip` (rebuilt on `RawTooltip` in Flutter 3.41.9) asserts with "multiple tickers" when tooltips reparent on tab switches; `FTooltip` does not.
- Use the helpers in `lib/desktop/widgets/` (`DesktopTooltip`, `showDesktopDialog`, `DesktopTappable`, ...), which supply the shell's defaults and a local `FTheme`; add a helper for a new primitive rather than using raw forui in panes.
- Open forui dialogs and sheets with `showDesktopDialog`, `showDesktopFDialog` or `showDesktopBottomSheet`. forui's own `showFDialog` and `showFSheet` dim the page with a backdrop filter that the browser drops on some pages once the dialog is open.
- The repo pins `forui: ^0.16.0`, and forui.dev documents the latest release, so check APIs against the 0.16 source in the pub cache.
- Do not bump forui casually: 0.24 removed `FThemes.zinc.dark`, which the shell uses, and 0.25 changed the missing-`FTheme` fallback. A real upgrade generates a matching dark theme (`dart run forui theme create`) and wraps the app once.
- Custom toolbar and action buttons copy the sidebar's look (`_SidebarItem` in `lib/desktop/shell/desktop_sidebar.dart`; example `lib/desktop/widgets/library/local_tree_action_button.dart`), not a stock `FButton`, which the owner rejected as foreign to the shell.
- The desktop Compact, List and Grid game cards (`desktop_game_card.dart`) do not have to match the phone's cards and may be redesigned for desktop.
- Board, eval bar, PV list and other in-screen widgets are not chrome and stay as they are.

## Reserved shortcut

`Cmd+Shift+F` (macOS) / `Ctrl+Shift+F` (Windows) opens global search from every route, pane, focus scope, text field and nested view. New shortcut maps must not take it, and overlays outside the shell's `Actions` must forward it.
