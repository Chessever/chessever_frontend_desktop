import 'package:chessever/desktop/services/chesscom_archive.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/site_page_registry.dart';
import 'package:chessever/desktop/site_pages/site_page_state.dart';
import 'package:chessever/desktop/services/desktop_attachment_location.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  test('every carried page keeps its chessever.com path', () {
    // chessever_web_frontend/src/components/footer.tsx and the marketing
    // routes under src/app/.
    expect(SitePage.about.path, '/about');
    expect(SitePage.faq.path, '/faq');
    expect(SitePage.privacy.path, '/privacy-policy');
    expect(SitePage.terms.path, '/terms-of-use');
    expect(SitePage.apps.path, '/apps');
    expect(SitePage.followchessAlternative.path, '/followchess-alternative');
    expect(SitePage.chessbaseAlternative.path, '/chessbase-alternative');
    for (final page in SitePage.values) {
      expect(SitePage.ofPath(page.path), page);
      expect(SitePage.ofPath('${page.path}/'), page);
      expect(sitePageDocument(page).page, page);
    }
    expect(SitePage.ofPath('/news'), isNull);
  });

  test('public page URLs round-trip to their own app tabs', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    for (final page in SitePage.values) {
      final uri = page.webAppUri;
      expect(uri.origin, 'https://app.chessever.com');
      expect(uri.path, page.path);
      expect(await openDesktopWebLocation(uri, container), isTrue);
      final tab = container.read(desktopTabsProvider).active!;
      expect(tab.kind, TabKind.sitePage);
      expect(container.read(desktopWebLocationProvider), uri.path);
      expect(
        sitePageForTab(tab, container.read(desktopSitePageByTabIdProvider)),
        page,
      );
    }
    expect(
      container
          .read(desktopTabsProvider)
          .tabs
          .where((tab) => tab.kind == TabKind.sitePage),
      hasLength(SitePage.values.length),
    );
  });

  test(
    'archive URLs and the download alias retain their full app location',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      for (final (path, page) in [
        ('/events/chesscom/titled-tuesday', SitePage.chesscomEvents),
        (
          '/events/chesscom/thursday/results?year=all&q=Hikaru',
          SitePage.chesscomEvents,
        ),
        ('/events/chesscom/earnings', SitePage.chesscomEvents),
        (
          '/events/chesscom/editions/titled-tuesday-2026-12-01',
          SitePage.chesscomEvents,
        ),
        ('/events/chesscom/players/hikaru-nakamura', SitePage.chesscomEvents),
        ('/download/app', SitePage.download),
      ]) {
        final uri = Uri.parse(path);
        expect(SitePage.ofPath(uri.path), page);
        expect(await openDesktopWebLocation(uri, container), isTrue);
        expect(container.read(desktopWebLocationProvider), path);
        expect(
          container.read(desktopTabsProvider).active?.kind,
          TabKind.sitePage,
        );
      }
      expect(SitePage.ofPath('/events/chesscom/unknown-series'), isNull);
      expect(SitePage.ofPath('/download/windows'), isNull);
    },
  );

  test('archive resolves legacy selectors and keeps explicit path selectors', () {
    expect(
      chesscomArchiveLocation(
        Uri.parse('/events/chesscom?series=titled-tuesday&view=earnings'),
      ),
      (
        view: ChesscomArchiveView.earnings,
        series: 'titled-tuesday',
        detail: null,
      ),
    );
    expect(
      chesscomArchiveLocation(
        Uri.parse(
          '/events/chesscom/thursday/results?series=bullet-brawl&view=earnings',
        ),
      ),
      (view: ChesscomArchiveView.results, series: 'thursday', detail: null),
    );
  });

  test(
    'website page links open one in-app tab per page, never the browser',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final website = <Uri>[];
      Future<bool> open(Uri uri) async {
        website.add(uri);
        return true;
      }

      expect(
        await openDesktopAttachment(
          Uri.parse('https://chessever.com/privacy-policy'),
          container,
          openWebsite: open,
        ),
        true,
      );
      final tabs = container.read(desktopTabsProvider);
      expect(tabs.active?.kind, TabKind.sitePage);
      expect(tabs.active?.title, 'Privacy policy');
      final privacyTab = tabs.active!.id;

      expect(
        await openDesktopWebLocation(
          Uri.parse('/terms-of-use'),
          container,
          openWebsite: open,
        ),
        true,
      );
      expect(container.read(desktopTabsProvider).active?.title, 'Terms of use');

      // Opening Privacy again returns to its tab instead of adding one.
      await openDesktopWebLocation(
        Uri.parse('/privacy-policy'),
        container,
        openWebsite: open,
      );
      final after = container.read(desktopTabsProvider);
      expect(after.active?.id, privacyTab);
      expect(after.tabs.where((t) => t.kind == TabKind.sitePage), hasLength(2));
      expect(website, isEmpty);
      expect(
        desktopAttachmentLocation(
          Uri.parse('https://chessever.com/faq'),
        )?.website,
        false,
      );
    },
  );

  test('a #section link records the anchor for the page tab', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    Future<bool> open(Uri uri) async => true;
    await openDesktopWebLocation(
      Uri.parse('/terms-of-use#billing'),
      container,
      openWebsite: open,
    );
    final tabId = container.read(desktopTabsProvider).active!.id;
    expect(
      container.read(desktopSitePageAnchorByTabIdProvider)[tabId],
      'billing',
    );
    // Reopening without a fragment clears a stale one.
    await openDesktopWebLocation(
      Uri.parse('/terms-of-use'),
      container,
      openWebsite: open,
    );
    expect(
      container.read(desktopSitePageAnchorByTabIdProvider).containsKey(tabId),
      isFalse,
    );
  });

  test(
    'creator cohort paths and queries survive tab and browser restores',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      const selected = '/watch/creators/language/french?gender=women&q=Botez';
      expect(
        await openDesktopWebLocation(Uri.parse(selected), container),
        isTrue,
      );
      expect(container.read(desktopWebLocationProvider), selected);
      final restore = captureDesktopWebPage(container);

      const other = '/watch/creators/language/german?activity=all';
      expect(await openDesktopWebLocation(Uri.parse(other), container), isTrue);
      expect(container.read(desktopWebLocationProvider), other);
      restore();
      expect(container.read(desktopWebLocationProvider), selected);
    },
  );

  test('Premium plan links stay in Flutter and retain the selection', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    for (final query in [
      'view=plans',
      'view=plans&interval=lifetime',
      'interval=month',
      'interval=year',
      'interval=lifetime',
    ]) {
      final uri = Uri.parse('https://chessever.com/premium?$query');
      expect(desktopAttachmentLocation(uri), (location: uri, website: false));
      expect(await openDesktopWebLocation(uri, container), isTrue);
      expect(container.read(desktopWebLocationProvider), '/premium?$query');
    }
    for (final query in [
      'action=checkout',
      'promo_code=partner',
      'return_to=desktop',
    ]) {
      final uri = Uri.parse('https://chessever.com/premium?$query');
      expect(desktopAttachmentLocation(uri), (location: uri, website: true));
    }
  });

  test('a restored tab finds its page by title', () {
    const tab = DesktopTab(id: 't9', kind: TabKind.sitePage, title: 'FAQ');
    expect(sitePageForTab(tab, const {}), SitePage.faq);
    expect(sitePageForTab(tab, const {'t9': SitePage.about}), SitePage.about);
  });

  test('a tab restored under a former label still finds its page', () {
    const tab = DesktopTab(
      id: 't10',
      kind: TabKind.sitePage,
      title: 'Give Premium',
    );
    expect(SitePage.gift.label, 'Gift Premium');
    expect(sitePageForTab(tab, const {}), SitePage.gift);
  });
}
