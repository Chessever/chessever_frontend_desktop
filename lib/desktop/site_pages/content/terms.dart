import 'package:chessever/desktop/site_pages/site_page_model.dart';

/// chessever.com/terms-of-use, ported word for word from
/// `chessever_web_frontend/src/app/terms-of-use/page.tsx`. Legal copy: change
/// it only when the website's text changes, and keep it identical.
///
/// The website page shows no lead paragraph under the title, so
/// [SitePageDocument.description] is empty.
const SitePageDocument kTermsPage = SitePageDocument(
  page: SitePage.terms,
  title: 'Terms of Use',
  description: '',
  updated: 'October 29, 2026',
  blocks: <SitePageBlock>[
    // 1
    SiteHeading('1. Acceptance of Terms'),
    SiteParagraph([
      SiteSpan(
        'By downloading, installing, or using the ChessEver mobile or desktop '
        'applications or website (together, the "App"), you agree to be bound '
        'by these Terms of Use ("Terms"). If you do not agree to these Terms, '
        'please do not use the App. These Terms constitute a legally binding '
        'agreement between you and ChessEver.',
      ),
    ]),

    // 2
    SiteHeading('2. About ChessEver'),
    SiteParagraph([
      SiteSpan(
        'ChessEver is the essential companion for chess enthusiasts. Our App '
        'provides a comprehensive platform for following the world of '
        'professional chess. Key features include:',
      ),
    ]),
    SiteList([
      [
        SiteSpan('Live Tournament Coverage:', bold: true),
        SiteSpan(
          ' Follow elite chess tournaments from around the world with '
          'real-time game updates and live move tracking.',
        ),
      ],
      [
        SiteSpan('Player Tracking:', bold: true),
        SiteSpan(
          ' Follow your favorite grandmasters and chess players, receive '
          'notifications when they play, and track their performance.',
        ),
      ],
      [
        SiteSpan('Game Analysis:', bold: true),
        SiteSpan(
          ' Review and analyze grandmaster games with integrated Stockfish '
          'engine evaluation to improve your understanding.',
        ),
      ],
      [
        SiteSpan('Chess Calendar:', bold: true),
        SiteSpan(
          ' Stay informed about upcoming tournaments, matches, and chess '
          'events worldwide.',
        ),
      ],
      [
        SiteSpan('Game Database:', bold: true),
        SiteSpan(
          ' Access a comprehensive library of chess games from major '
          'tournaments and elite players.',
        ),
      ],
    ]),

    // 3
    SiteHeading('3. User Accounts'),
    SiteParagraph([
      SiteSpan(
        'To access certain features, you may need to create an account. When '
        'doing so, you agree to:',
      ),
    ]),
    SiteList([
      [
        SiteSpan(
          'Provide accurate, current, and complete information during '
          'registration',
        ),
      ],
      [SiteSpan('Maintain and promptly update your account information')],
      [SiteSpan('Keep your login credentials secure and confidential')],
      [
        SiteSpan(
          'Notify us immediately of any unauthorized use of your account',
        ),
      ],
      [
        SiteSpan(
          'Accept full responsibility for all activities that occur under '
          'your account',
        ),
      ],
      [
        SiteSpan(
          'Not share your account with others or create multiple accounts',
        ),
      ],
    ]),
    SiteParagraph([
      SiteSpan(
        'We reserve the right to suspend or terminate accounts that violate '
        'these Terms or remain inactive for extended periods.',
      ),
    ]),

    // 4
    SiteHeading('4. Premium Subscription'),
    SiteParagraph([
      SiteSpan(
        'ChessEver offers a Premium subscription that unlocks enhanced '
        'features for serious chess enthusiasts:',
      ),
    ]),
    SiteHeading('Premium Benefits Include:', level: 3),
    SiteList([
      [
        SiteSpan('Countrymen & Favorites:', bold: true),
        SiteSpan(
          ' Follow players from your country and create a personalized list '
          'of favorite players with priority notifications.',
        ),
      ],
      [
        SiteSpan('Opponent Preparation Tools:', bold: true),
        SiteSpan(
          ' Access comprehensive player statistics and game history to '
          'prepare for your own tournament opponents.',
        ),
      ],
      [
        SiteSpan('Unlimited Studies:', bold: true),
        SiteSpan(
          ' Create, save, and organize unlimited chess studies and analysis '
          'for personal improvement.',
        ),
      ],
      [
        SiteSpan('Advanced Search & Filters:', bold: true),
        SiteSpan(
          ' Use powerful search filters to find specific games, openings, '
          'players, and tournaments in our database.',
        ),
      ],
      [
        SiteSpan('Full Library Access:', bold: true),
        SiteSpan(
          ' Unlock complete access to our chess game database and library '
          'features.',
        ),
      ],
      [
        SiteSpan('Ad-Free Experience:', bold: true),
        SiteSpan(' Enjoy the App without any advertisements.'),
      ],
      [
        SiteSpan('Priority Support:', bold: true),
        SiteSpan(' Get faster responses from our support team.'),
      ],
    ]),

    SiteHeading(
      'Fair Use of "Unlimited" Features:',
      level: 3,
      anchor: 'fair-use',
    ),
    SiteParagraph([
      SiteSpan(
        'Premium features marketed as "unlimited" are subject to a fair-use '
        'ceiling of ',
      ),
      SiteSpan('100,000', bold: true),
      SiteSpan(' items per feature, per account. This applies to:'),
    ]),
    SiteList([
      [
        SiteSpan('Stored games:', bold: true),
        SiteSpan(' up to 100,000 saved games per account.'),
      ],
      [
        SiteSpan('Favorite players:', bold: true),
        SiteSpan(' up to 100,000 favorited players per account.'),
      ],
    ]),
    SiteParagraph([
      SiteSpan(
        'This cap exists solely to prevent automated abuse and protect '
        'platform stability. It is intentionally far above any realistic '
        'usage pattern; no legitimate human user is expected to reach it. If '
        'you believe you have a valid need exceeding this limit, contact ',
      ),
      SiteSpan('info@chessever.com', href: 'mailto:info@chessever.com'),
      SiteSpan('.'),
    ]),

    SiteHeading('Subscription Plans:', level: 3),
    SiteList([
      [
        SiteSpan('Monthly Subscription:', bold: true),
        SiteSpan(
          ' Billed monthly at the price displayed in the App Store, Google '
          'Play Store, or Stripe Checkout at the time of purchase.',
        ),
      ],
      [
        SiteSpan('Annual Subscription:', bold: true),
        SiteSpan(
          ' Billed once per year at a discounted rate compared to monthly '
          'billing.',
        ),
      ],
    ]),

    SiteHeading('Billing Terms:', level: 3, anchor: 'billing'),
    SiteList([
      [
        SiteSpan('Auto-Renewal:', bold: true),
        SiteSpan(
          ' Subscriptions automatically renew until cancelled. For Apple '
          'subscriptions, cancel at least 24 hours before the current period '
          'ends; Apple may charge for renewal during those final 24 hours. '
          'Google Play and Stripe renewal and cancellation terms are shown at '
          'checkout and in your billing account.',
        ),
      ],
      [
        SiteSpan('Billing:', bold: true),
        SiteSpan(
          ' Purchases made in our iOS and Mac App Store apps are charged to '
          'your Apple Account through Apple in-app purchase. Google Play '
          'purchases are charged through Google Play. Purchases on '
          'ChessEver.com and in desktop editions downloaded directly from '
          'ChessEver are processed through Stripe. The billing provider is '
          'determined by where you purchased, not by the device you use to '
          'access ChessEver.',
        ),
      ],
      [
        SiteSpan('Price Changes:', bold: true),
        SiteSpan(
          ' Subscription prices may change. You will be notified in advance '
          'of any price changes.',
        ),
      ],
      [
        SiteSpan('Free Trials:', bold: true),
        SiteSpan(
          ' If a free trial is offered, any unused portion will be forfeited '
          'when you purchase a subscription. Plans bought through Stripe on '
          'ChessEver.com or in desktop editions downloaded directly from '
          'ChessEver may start with a free trial for first-time subscribers: '
          '3 days on the monthly plan and 7 days on the annual plan. A '
          'payment card is required. Unless you cancel before the trial ends, '
          'your card is then charged the price shown at checkout and the plan '
          'renews until cancelled. The trial is available once per person; we '
          'may end a repeated trial without charging you. We may change or '
          'withdraw the offer for new trials at any time. Trials in the Apple '
          'and Google stores follow the terms shown there.',
        ),
      ],
      [
        SiteSpan('Cancellation:', bold: true),
        SiteSpan(' Manage Apple subscriptions in your '),
        SiteSpan(
          'Apple subscription settings',
          href: 'https://apps.apple.com/account/subscriptions',
        ),
        SiteSpan(', Google Play subscriptions in '),
        SiteSpan(
          'Google Play',
          href: 'https://play.google.com/store/account/subscriptions',
        ),
        SiteSpan(
          ', and Stripe subscriptions through Manage subscription on your ',
        ),
        SiteSpan('ChessEver Account page', href: '/account'),
        SiteSpan(
          '. Cancellation stops future renewals; access normally continues '
          'until the paid period ends, subject to the provider\'s terms.',
        ),
      ],
      [
        SiteSpan('Refunds:', bold: true),
        SiteSpan(' For Apple purchases, '),
        SiteSpan(
          'request a refund from Apple',
          href: 'https://reportaproblem.apple.com/',
        ),
        SiteSpan(
          '. Google Play purchases follow Google\'s refund process. For '
          'purchases processed through Stripe, contact ',
        ),
        SiteSpan('info@chessever.com', href: 'mailto:info@chessever.com'),
        SiteSpan(
          '. Refund eligibility is subject to the applicable provider terms '
          'and your statutory rights.',
        ),
      ],
    ]),
    SiteParagraph([
      SiteSpan(
        'Deleting your ChessEver account does not cancel subscriptions or '
        'request a refund. Apple billing continues until cancelled through '
        'Apple. Please cancel with your billing provider before deleting your '
        'account; immediate account deletion remains available even with an '
        'active subscription. See ',
      ),
      SiteSpan(
        'account deletion and data retention',
        href: '/privacy-policy#account-deletion',
      ),
      SiteSpan(' for details.'),
    ]),

    SiteHeading('Lifetime Purchase:', level: 3, anchor: 'lifetime'),
    SiteList([
      [
        SiteSpan('One-Time Payment:', bold: true),
        SiteSpan(
          ' Lifetime is a single payment, not a subscription. It does not '
          'auto-renew, there is nothing to cancel, and it is not affected by '
          'later changes to Premium subscription prices.',
        ),
      ],
      [
        SiteSpan('Final Sale:', bold: true),
        SiteSpan(
          ' For website and direct-download desktop purchases processed '
          'through Stripe, Lifetime purchases are final except where '
          'applicable law requires a refund. Apple and Google Play purchases '
          'follow the relevant store\'s refund terms. Nothing in these Terms '
          'limits mandatory consumer rights.',
        ),
      ],
      [
        SiteSpan('Limited Availability:', bold: true),
        SiteSpan(
          ' Lifetime is offered as a limited release and may be withdrawn '
          'from sale at any time. Withdrawal from sale does not affect '
          'purchases already completed.',
        ),
      ],
      [
        SiteSpan('Reversed Payments:', bold: true),
        SiteSpan(
          ' If a Lifetime payment is reversed, charged back, or otherwise '
          'returned to you for any reason, the Lifetime access granted by '
          'that payment ends.',
        ),
      ],
    ]),

    // 5
    SiteHeading('5. Ethical Use & Community Standards'),
    SiteParagraph([
      SiteSpan(
        'ChessEver is committed to fostering a positive and respectful chess '
        'community. We expect all users to uphold the spirit of fair play and '
        'sportsmanship that chess represents. You agree to:',
      ),
    ]),
    SiteList([
      [
        SiteSpan('Respect the Chess Community:', bold: true),
        SiteSpan(
          ' Treat fellow chess enthusiasts, players, and content with respect '
          'and dignity.',
        ),
      ],
      [
        SiteSpan('Use Content Responsibly:', bold: true),
        SiteSpan(
          ' Do not misuse game data, player information, or analysis tools '
          'for harassment, cheating in external games, or any malicious '
          'purpose.',
        ),
      ],
      [
        SiteSpan('Maintain Fair Play:', bold: true),
        SiteSpan(
          ' Do not use our analysis tools or game data to gain unfair '
          'advantages in ongoing online or over-the-board games you are '
          'participating in.',
        ),
      ],
      [
        SiteSpan('Respect Intellectual Property:', bold: true),
        SiteSpan(
          ' Do not redistribute, commercially exploit, or claim ownership of '
          'game data, analysis, or content provided through the App.',
        ),
      ],
      [
        SiteSpan('Accurate Information:', bold: true),
        SiteSpan(
          ' Do not spread misinformation about players, tournaments, or game '
          'results.',
        ),
      ],
    ]),

    // 6
    SiteHeading('6. Prohibited Conduct'),
    SiteParagraph([SiteSpan('You agree NOT to:')]),
    SiteList([
      [
        SiteSpan(
          'Use the App for any unlawful, fraudulent, or harmful purpose',
        ),
      ],
      [
        SiteSpan(
          'Attempt to gain unauthorized access to any part of the App, other '
          'users\' accounts, or our systems',
        ),
      ],
      [
        SiteSpan(
          'Interfere with, disrupt, or overload the App, servers, or networks',
        ),
      ],
      [
        SiteSpan(
          'Reverse engineer, decompile, disassemble, or attempt to derive the '
          'source code of the App',
        ),
      ],
      [
        SiteSpan(
          'Use automated systems, bots, scrapers, or other tools to access '
          'the App without permission',
        ),
      ],
      [
        SiteSpan(
          'Circumvent, disable, or interfere with security features of the '
          'App',
        ),
      ],
      [
        SiteSpan(
          'Use the App to transmit malware, viruses, or other harmful code',
        ),
      ],
      [SiteSpan('Collect or harvest user data without authorization')],
      [
        SiteSpan(
          'Impersonate any person or entity, or falsely claim affiliation '
          'with any person or entity',
        ),
      ],
      [
        SiteSpan(
          'Use the App in any manner that could damage, disable, or impair '
          'our services',
        ),
      ],
      [
        SiteSpan(
          'Violate any applicable local, state, national, or international '
          'law or regulation',
        ),
      ],
    ]),

    // 7
    SiteHeading('7. Intellectual Property Rights'),
    SiteParagraph([
      SiteSpan(
        'The App, including its design, features, functionality, code, '
        'graphics, logos, and content created by ChessEver, is owned by '
        'ChessEver and protected by copyright, trademark, and other '
        'intellectual property laws.',
      ),
    ]),
    SiteParagraph([
      SiteSpan('Your License:', bold: true),
      SiteSpan(
        ' We grant you a limited, non-exclusive, non-transferable, revocable '
        'license to use the App for personal, non-commercial purposes in '
        'accordance with these Terms.',
      ),
    ]),
    SiteParagraph([
      SiteSpan('Restrictions:', bold: true),
      SiteSpan(
        ' You may not copy, modify, distribute, sell, lease, or create '
        'derivative works based on the App without our express written '
        'permission.',
      ),
    ]),

    // 7a
    SiteHeading('7a. Affiliate & Creator Program'),
    SiteParagraph([
      SiteSpan(
        'ChessEver runs an invitation-based affiliate program that '
        'compensates approved creators, chess content producers, and media '
        'partners for driving new subscribers to the app. By using the App '
        'you acknowledge that:',
      ),
    ]),
    SiteList([
      [
        SiteSpan('Attribution:', bold: true),
        SiteSpan(
          ' When you open the App or visit our website through an affiliate '
          'link, we use AppsFlyer and first-party checkout attribution to '
          'determine whether you arrived through that link, a creator\'s '
          'OneLink, or an organic source. This attribution helps us pay '
          'creators accurately and improve our marketing.',
        ),
      ],
      [
        SiteSpan('Partner Reporting:', bold: true),
        SiteSpan(
          ' Affiliates receive aggregated statistics (number of installs, '
          'conversions, and revenue) attributed to their link. They do not '
          'receive your personal information such as email, name, or account '
          'ID.',
        ),
      ],
      [
        SiteSpan('Commission Payout:', bold: true),
        SiteSpan(
          ' Commissions are calculated from verified Apple or Google Play '
          'transactions delivered via RevenueCat webhooks and verified web '
          'subscriptions delivered via Stripe webhooks. Refunds automatically '
          'reverse the commission. Payouts happen only after a refund window '
          'has passed to protect both affiliates and ChessEver.',
        ),
      ],
      [
        SiteSpan('Your Consent to Tracking (iOS):', bold: true),
        SiteSpan(
          ' Attribution on iOS requires the IDFA identifier. The first time '
          'you open the App we ask via Apple\'s App Tracking Transparency '
          'prompt. If you decline, attribution still works through Apple\'s '
          'privacy-preserving SKAdNetwork but with less detail. See our '
          'Privacy Policy for details and instructions on revoking '
          'permission.',
        ),
      ],
      [
        SiteSpan('No Pay-to-Play:', bold: true),
        SiteSpan(
          ' Participation in the affiliate program does not influence product '
          'or editorial decisions. All game data, analysis, and rankings shown '
          'in the App are independent of affiliate revenue.',
        ),
      ],
    ]),
    SiteParagraph([
      SiteSpan('To apply as an affiliate, visit '),
      SiteSpan('partner.chessever.com', href: 'https://partner.chessever.com'),
      SiteSpan('.'),
    ]),

    // 8
    SiteHeading('8. Third-Party Content & Data Sources'),
    SiteParagraph([
      SiteSpan(
        'The App displays chess game data, tournament information, player '
        'statistics, and related content that may be sourced from third '
        'parties, including but not limited to:',
      ),
    ]),
    SiteList([
      [SiteSpan('Official tournament organizers and chess federations')],
      [SiteSpan('Chess platforms and databases (e.g., Lichess)')],
      [SiteSpan('FIDE and national chess organizations')],
    ]),
    SiteParagraph([
      SiteSpan(
        'While we strive for accuracy and timeliness, we do not guarantee the '
        'completeness, accuracy, or reliability of third-party content. Game '
        'moves, results, and player information are provided for '
        'informational and entertainment purposes only.',
      ),
    ]),

    // 9
    SiteHeading('9. Disclaimer of Warranties'),
    SiteParagraph([
      SiteSpan(
        'THE APP IS PROVIDED "AS IS" AND "AS AVAILABLE" WITHOUT WARRANTIES OF '
        'ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO '
        'WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE, '
        'NON-INFRINGEMENT, OR ACCURACY. WE DO NOT WARRANT THAT THE APP WILL '
        'BE UNINTERRUPTED, SECURE, ERROR-FREE, OR FREE OF VIRUSES OR OTHER '
        'HARMFUL COMPONENTS. YOUR USE OF THE APP IS AT YOUR OWN RISK.',
      ),
    ]),

    // 10
    SiteHeading('10. Limitation of Liability'),
    SiteParagraph([
      SiteSpan(
        'TO THE MAXIMUM EXTENT PERMITTED BY APPLICABLE LAW, CHESSEVER AND ITS '
        'OFFICERS, DIRECTORS, EMPLOYEES, AND AGENTS SHALL NOT BE LIABLE FOR '
        'ANY INDIRECT, INCIDENTAL, SPECIAL, CONSEQUENTIAL, OR PUNITIVE '
        'DAMAGES, INCLUDING BUT NOT LIMITED TO LOSS OF PROFITS, DATA, USE, OR '
        'GOODWILL, ARISING FROM OR RELATED TO YOUR USE OF THE APP, REGARDLESS '
        'OF WHETHER SUCH DAMAGES WERE FORESEEABLE OR WHETHER WE WERE ADVISED '
        'OF THE POSSIBILITY OF SUCH DAMAGES.',
      ),
    ]),

    // 11
    SiteHeading('11. Indemnification'),
    SiteParagraph([
      SiteSpan(
        'You agree to indemnify, defend, and hold harmless ChessEver and its '
        'officers, directors, employees, and agents from and against any '
        'claims, liabilities, damages, losses, costs, or expenses (including '
        'reasonable attorneys\' fees) arising from your use of the App, your '
        'violation of these Terms, or your violation of any rights of '
        'another.',
      ),
    ]),

    // 12
    SiteHeading('12. Account Termination'),
    SiteParagraph([
      SiteSpan(
        'We reserve the right to suspend or terminate your access to the App '
        'at any time, with or without notice, for conduct that we believe:',
      ),
    ]),
    SiteList([
      [SiteSpan('Violates these Terms of Use')],
      [SiteSpan('Is harmful to other users, us, or third parties')],
      [SiteSpan('Is fraudulent, abusive, or illegal')],
    ]),
    SiteParagraph([
      SiteSpan(
        'You may permanently delete your own account through Delete Account '
        'in the app\'s account settings or on the ',
      ),
      SiteSpan('Account page', href: '/account'),
      SiteSpan(
        '. Account-data removal, any pending Apple sign-in disconnection, and '
        'retained records are described in our ',
      ),
      SiteSpan('Privacy Policy', href: '/privacy-policy#account-deletion'),
      SiteSpan('. Deletion does not cancel subscription billing.'),
    ]),
    SiteParagraph([
      SiteSpan(
        'Upon termination, your right to use the App will immediately cease. '
        'Any provisions of these Terms that by their nature should survive '
        'termination shall survive.',
      ),
    ]),

    // 13
    SiteHeading('13. Changes to Terms'),
    SiteParagraph([
      SiteSpan(
        'We may modify these Terms at any time at our sole discretion. We '
        'will notify you of material changes by posting the updated Terms in '
        'the App and/or sending you a notification. Your continued use of the '
        'App after such changes constitutes your acceptance of the modified '
        'Terms. We encourage you to review these Terms periodically.',
      ),
    ]),

    // 14
    SiteHeading('14. Governing Law & Disputes'),
    SiteParagraph([
      SiteSpan(
        'These Terms shall be governed by and construed in accordance with '
        'the laws of the jurisdiction in which ChessEver operates, without '
        'regard to its conflict of law provisions. Any disputes arising from '
        'or relating to these Terms or your use of the App shall be resolved '
        'through good-faith negotiation. If a resolution cannot be reached, '
        'disputes shall be submitted to binding arbitration or the '
        'appropriate courts in our jurisdiction.',
      ),
    ]),

    // 15
    SiteHeading('15. Severability'),
    SiteParagraph([
      SiteSpan(
        'If any provision of these Terms is found to be unenforceable or '
        'invalid, that provision shall be limited or eliminated to the '
        'minimum extent necessary, and the remaining provisions shall remain '
        'in full force and effect.',
      ),
    ]),

    // 16
    SiteHeading('16. Entire Agreement'),
    SiteParagraph([
      SiteSpan(
        'These Terms, together with our Privacy Policy, constitute the entire '
        'agreement between you and ChessEver regarding your use of the App '
        'and supersede any prior agreements or understandings.',
      ),
    ]),

    // 17
    SiteHeading('17. Contact Us'),
    SiteParagraph([
      SiteSpan(
        'If you have any questions, concerns, or feedback about these Terms '
        'of Use or the App, please contact us at:',
      ),
    ]),
    // The website's contact box: each line keeps its link, so these are
    // paragraphs rather than SiteFacts (whose values cannot carry a link).
    SiteParagraph([
      SiteSpan('Email:', bold: true),
      SiteSpan(' '),
      SiteSpan('info@chessever.com', href: 'mailto:info@chessever.com'),
    ]),
    SiteParagraph([
      SiteSpan('X:', bold: true),
      SiteSpan(' '),
      SiteSpan('@chesseverapp', href: 'https://x.com/chesseverapp'),
    ]),
  ],
);
