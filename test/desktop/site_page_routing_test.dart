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

  test('native public pages round-trip to their own app tabs', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    for (final page in SitePage.values) {
      final uri = page.webAppUri;
      expect(uri.origin, 'https://app.chessever.com');
      expect(uri.path, page.path);
      expect(
        await openDesktopWebLocation(uri, container, isWeb: false),
        isTrue,
      );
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

  test('browser Premium links leave the current workspace intact', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final website = <Uri>[];
    Future<bool> open(Uri uri) async {
      website.add(uri);
      return true;
    }

    Future<bool> go(Uri uri) =>
        openDesktopWebLocation(uri, container, isWeb: true, openWebsite: open);
    expect(await go(SitePage.about.webAppUri), isTrue);
    final previous = container.read(desktopTabsProvider);
    expect(previous.active?.title, 'About');
    expect(website, isEmpty);

    const selection = '?interval=year&promo_code=A%2BB&ref=1&ref=2#plans';
    for (final (link, suffix) in [
      (SitePage.premium.webAppUri, ''),
      (Uri.parse('/premium/'), ''),
      (Uri.parse('/premium#features'), '#features'),
      (Uri.parse('/premium?view=plans'), '?view=plans'),
      (Uri.parse('/pricing$selection'), selection),
      (Uri.parse('/premium/$selection'), selection),
    ]) {
      expect(await go(link), isTrue, reason: link.toString());
      expect(website.single.toString(), 'https://chessever.com/premium$suffix');
      website.clear();
      expect(container.read(desktopTabsProvider), same(previous));
      expect(container.read(desktopWebLocationProvider), '/about');
    }
  });

  test('only trusted Premium links hand off from browser content', () {
    const path = '/premium?ref=1&ref=2#plans';
    for (final origin in [
      'https://chessever.com',
      'https://www.chessever.com',
      'https://app.chessever.com',
      'https://chessever.com/webapp',
    ]) {
      expect(
        desktopAttachmentLocation(Uri.parse('$origin$path'), isWeb: true),
        (location: Uri.parse('https://chessever.com$path'), website: true),
      );
    }
    for (final origin in [
      'https://unrelated.example',
      'https://chessever.com:444',
    ]) {
      expect(
        desktopAttachmentLocation(Uri.parse('$origin$path'), isWeb: true),
        isNull,
      );
    }
    final gift = SitePage.gift.websiteUri;
    expect(desktopAttachmentLocation(gift, isWeb: true), (
      location: gift,
      website: false,
    ));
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

  test('links to interactive pricing can leave the Premium overview', () {
    final uri = Uri.parse('https://chessever.com/premium?view=plans');
    expect(desktopAttachmentLocation(uri), (location: uri, website: true));
  });

  test('a restored tab finds its page by title', () {
    const tab = DesktopTab(id: 't9', kind: TabKind.sitePage, title: 'FAQ');
    expect(sitePageForTab(tab, const {}), SitePage.faq);
    expect(sitePageForTab(tab, const {'t9': SitePage.about}), SitePage.about);
  });
}
