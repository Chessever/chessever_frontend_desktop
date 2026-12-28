import 'package:chessever/desktop/site_pages/site_page_model.dart';

/// chessever.com/privacy-policy, word for word.
///
/// Ported from `chessever_web_frontend/src/app/privacy-policy/page.tsx`.
/// The page shows no lead paragraph, so [SitePageDocument.description] is
/// empty. Table cells are plain strings, so the provider privacy links in
/// section 9's table keep their link text without the link.
const SitePageDocument kPrivacyPage = SitePageDocument(
  page: SitePage.privacy,
  title: 'Privacy Policy',
  description: '',
  updated: 'October 29, 2026',
  blocks: <SitePageBlock>[
    SiteHeading('1. Introduction'),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Welcome to ChessEver. We are committed to protecting your privacy and ensuring you have a positive experience using our app. This Privacy Policy explains how we collect, use, disclose, and safeguard your information when you use our mobile and desktop applications, website, and AI assistant.',
      ),
    ]),
    SiteHeading('2. Information We Collect'),
    SiteParagraph(<SiteSpan>[
      SiteSpan('We may collect the following types of information:'),
    ]),
    SiteList(<List<SiteSpan>>[
      <SiteSpan>[
        SiteSpan('Account Information:', bold: true),
        SiteSpan(
          ' When you create an account, we collect your email address and username.',
        ),
      ],
      <SiteSpan>[
        SiteSpan('Usage Data:', bold: true),
        SiteSpan(
          ' We collect information about how you use the app, including features accessed, games viewed, and tournaments followed.',
        ),
      ],
      <SiteSpan>[
        SiteSpan('Device Information:', bold: true),
        SiteSpan(
          ' We may collect device type, operating system, and unique device identifiers for analytics and app improvement.',
        ),
      ],
      <SiteSpan>[
        SiteSpan('AI Assistant:', bold: true),
        SiteSpan(
          ' We receive the text you submit to Botvinnik, including any personal information you include. We store conversations, replies, and feedback with your account. Requests may include your language, timezone, app platform and version, and current chess screen context, such as an event, game, or player.',
        ),
      ],
      <SiteSpan>[
        SiteSpan('Purchase Information:', bold: true),
        SiteSpan(
          ' Purchases made in our iOS and Mac App Store apps are billed by Apple. Google Play purchases are billed by Google. Purchases on our website and in desktop editions downloaded directly from ChessEver or from the Microsoft Store use Stripe. We receive purchase identifiers and subscription status to provide Premium access; we do not store your full payment card details.',
        ),
      ],
    ]),
    SiteHeading('Google Sign-In', level: 3),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'If you choose Sign in with Google, Google provides ChessEver with your email address, name, profile photo, and a unique Google account identifier. We use this information only to create and authenticate your ChessEver account, associate your ChessEver activity with that account, and display your account profile.',
      ),
    ]),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'ChessEver requests only the basic authentication scopes needed for sign-in. We do not use Google Sign-In to access your Gmail, Google Drive, contacts, calendar, or other Google services, and we do not sell Google account information or use it for advertising.',
      ),
    ]),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'You can stop using Google Sign-In at any time. To delete your ChessEver account and associated personal data, use Delete Account in the app\'s account settings or on our ',
      ),
      SiteSpan('Account page', href: '/account'),
      SiteSpan('. If you cannot access your account, contact '),
      SiteSpan('info@chessever.com', href: 'mailto:info@chessever.com'),
      SiteSpan(
        ' for help. You can also remove ChessEver\'s access from your Google Account settings; removing access does not by itself delete data already stored in your ChessEver account.',
      ),
    ]),
    SiteHeading('3. How We Use Your Information'),
    SiteParagraph(<SiteSpan>[
      SiteSpan('We use the information we collect to:'),
    ]),
    SiteList(<List<SiteSpan>>[
      <SiteSpan>[SiteSpan('Provide, maintain, and improve our services')],
      <SiteSpan>[
        SiteSpan('Personalize your experience and deliver relevant content'),
      ],
      <SiteSpan>[SiteSpan('Process transactions and manage subscriptions')],
      <SiteSpan>[
        SiteSpan(
          'Send you notifications about tournaments, games, and updates',
        ),
      ],
      <SiteSpan>[SiteSpan('Analyze usage patterns to improve the app')],
      <SiteSpan>[SiteSpan('Respond to your comments, questions, and requests')],
      <SiteSpan>[
        SiteSpan(
          'Process AI assistant messages and conversation context through AI services to answer chess and ChessEver questions, retrieve supporting information, and handle feedback',
        ),
      ],
    ]),
    SiteHeading('4. Data Sharing and Disclosure'),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'We do not sell your personal information. We may share your information in the following circumstances:',
      ),
    ]),
    SiteList(<List<SiteSpan>>[
      <SiteSpan>[
        SiteSpan('Service Providers:', bold: true),
        SiteSpan(
          ' We may share data with third-party service providers who assist us in operating the app (e.g., analytics, cloud hosting, attribution, crash reporting). See Section 9 for a full list.',
        ),
      ],
      <SiteSpan>[
        SiteSpan('Affiliate & Creator Partners:', bold: true),
        SiteSpan(
          ' If you install the app or buy on the website through an affiliate or creator link, we share aggregated and limited user-level attribution, event, and conversion data with that partner through AppsFlyer and our affiliate dashboards so they can measure referrals and receive their commission. We do not share your email address, name, or direct identifiers with affiliate partners without your explicit consent.',
        ),
      ],
      <SiteSpan>[
        SiteSpan('Legal Requirements:', bold: true),
        SiteSpan(
          ' We may disclose information if required by law or in response to valid requests by public authorities.',
        ),
      ],
      <SiteSpan>[
        SiteSpan('Business Transfers:', bold: true),
        SiteSpan(
          ' In the event of a merger, acquisition, or sale of assets, your information may be transferred.',
        ),
      ],
    ]),
    SiteHeading('4a. Advertising Identifiers & Attribution'),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'We use attribution technology to understand how people discover ChessEver — whether through search, word of mouth, a creator or affiliate link, or a paid campaign. This allows us to compensate the partners who bring users to the app and invest in channels that actually grow a healthy community.',
      ),
    ]),
    SiteHeading('Identifiers We May Process', level: 3),
    SiteList(<List<SiteSpan>>[
      <SiteSpan>[
        SiteSpan('IDFA (iOS):', bold: true),
        SiteSpan(
          ' Apple\'s Identifier for Advertisers. Only collected if you explicitly grant permission through the App Tracking Transparency (ATT) prompt on iOS 14.5 and later. If you decline, we do not collect IDFA and instead rely on Apple\'s privacy-preserving SKAdNetwork framework.',
        ),
      ],
      <SiteSpan>[
        SiteSpan('GAID (Android):', bold: true),
        SiteSpan(
          ' Google\'s Advertising ID. You can reset it or opt out of personalized advertising through your device\'s Google Settings at any time.',
        ),
      ],
      <SiteSpan>[
        SiteSpan('AppsFlyer ID / Web ID:', bold: true),
        SiteSpan(
          ' A random identifier created by AppsFlyer for app installs or website visits. It is not tied to your real-world identity and cannot be used to contact you.',
        ),
      ],
      <SiteSpan>[
        SiteSpan('Install Referrer:', bold: true),
        SiteSpan(
          ' On Android, the Google Play Install Referrer is used to match an install to the click that drove it.',
        ),
      ],
      <SiteSpan>[
        SiteSpan('Campaign & Creative Parameters:', bold: true),
        SiteSpan(
          ' UTM-style parameters, affiliate codes, and creator sub-IDs embedded in the OneLink you click.',
        ),
      ],
    ]),
    SiteHeading('Your Choice (iOS)', level: 3),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'On iOS, we will ask you for permission to use IDFA the first time you open the app. You can change your decision at any time in ',
      ),
      SiteSpan('Settings → Privacy & Security → Tracking', bold: true),
      SiteSpan(', and within '),
      SiteSpan('Settings → ChessEver → Allow Tracking', bold: true),
      SiteSpan(
        '. If you decline or later revoke permission, attribution continues to work through Apple\'s SKAdNetwork, which is aggregated and cannot identify you.',
      ),
    ]),
    SiteHeading('Your Choice (Android)', level: 3),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'On Android you can reset or delete your advertising ID at any time under ',
      ),
      SiteSpan('Settings → Privacy → Ads', bold: true),
      SiteSpan(
        '. Enabling "Delete advertising ID" causes Google to return a string of zeros, which AppsFlyer and ChessEver treat as no-tracking.',
      ),
    ]),
    SiteHeading('4b. AI Assistant (Botvinnik)', anchor: 'ai-assistant'),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Botvinnik is designed for chess questions and ChessEver help, including directions to our privacy policy and service terms. AI answers can be incorrect. Please do not submit sensitive information; personal information you include in a message may reach our service providers and is not automatically removed.',
      ),
    ]),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'ChessEver sends your messages and recent conversation history, including earlier assistant replies, to Cloudflare Workers AI to generate answers. Language, timezone, app platform and version, and current event, game, or player screen context may also be included. The assistant can retrieve chess records and supporting material, which are supplied to the AI when answering. This processing is not limited to the text of your latest message.',
      ),
    ]),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'AI and research requests are made through ChessEver infrastructure. We do not add your account email, account user ID, or sign-in token to the model messages. This does not make conversations anonymous: ChessEver stores chat history with your account, and your messages or screen context may contain identifying information. Providers also process connection and service metadata from our infrastructure.',
      ),
    ]),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'For questions requiring external research, search terms derived from your question may be sent to TinyFish Search, and source URLs to TinyFish Fetch. Useful retrieved evidence and associated research queries may be saved in our chess knowledge bank for later answers. Personal information included in your question can also appear in derived search terms.',
      ),
    ]),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Cloudflare states that Workers AI customer content is not used to train models or improve its or third-party services without explicit consent. This is Cloudflare\'s stated policy, not a promise that ChessEver conversations are never stored. See ',
      ),
      SiteSpan(
        'Cloudflare Workers AI data usage',
        href:
            'https://developers.cloudflare.com/workers-ai/platform/data-usage/',
      ),
      SiteSpan(' and the provider links below for their published practices.'),
    ]),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Using the assistant is optional. You can stop sending messages at any time. For access, deletion, consent questions, or information about provider retention, review, and international processing, contact ',
      ),
      SiteSpan('info@chessever.com', href: 'mailto:info@chessever.com'),
      SiteSpan(
        '. Stopping use does not itself delete stored conversations. Our data-retention and rights sections also apply to assistant data.',
      ),
    ]),
    SiteHeading('5. Data Security'),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'We implement appropriate technical and organizational measures to protect your personal information against unauthorized access, alteration, disclosure, or destruction. However, no method of transmission over the Internet or electronic storage is 100% secure.',
      ),
    ]),
    SiteHeading(
      '6. Data Retention and Account Deletion',
      anchor: 'account-deletion',
    ),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'We retain personal information while your account is active or as needed to provide our services. You can initiate permanent account deletion in the app\'s account settings or by signing in to the ',
      ),
      SiteSpan('Account page', href: '/account'),
      SiteSpan(
        ' and choosing Delete Account. You do not need to contact support or wait for a subscription to expire to use this option.',
      ),
    ]),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Account deletion removes your ChessEver account and starts removal of its associated personal data. Some associated service data may be queued for removal after the account itself is deleted; the deletion confirmation tells you when this is pending. Contact ',
      ),
      SiteSpan('info@chessever.com', href: 'mailto:info@chessever.com'),
      SiteSpan(
        ' if you need help checking its status. Not every record disappears immediately from every system: records required by law, including applicable transaction records, may be retained, and copies may remain in backups until those backups expire. We may retain the limited information needed to finish a pending sign-in disconnection. Payment and other service providers may retain records under their own legal obligations and retention policies.',
      ),
    ]),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Removing associated service data and disconnecting Sign in with Apple are separate steps. The deletion confirmation tells you if Apple disconnection is still pending or if you need to remove the connection in your Apple Account settings. A pending disconnection does not mean your ChessEver account is still active. Removing Apple or Google sign-in access by itself does not delete your ChessEver account.',
      ),
    ]),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Deleting your account does not cancel a subscription or request a refund. Apple billing continues until you cancel in your ',
      ),
      SiteSpan(
        'Apple subscription settings',
        href: 'https://apps.apple.com/account/subscriptions',
      ),
      SiteSpan(
        '. For Google Play or Stripe purchases, cancel with that provider before deleting your account. You can still delete your account immediately. See our ',
      ),
      SiteSpan('billing terms', href: '/terms-of-use#billing'),
      SiteSpan(' or contact '),
      SiteSpan('info@chessever.com', href: 'mailto:info@chessever.com'),
      SiteSpan(' if you need help accessing a billing portal after deletion.'),
    ]),
    SiteHeading('7. Your Rights'),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Depending on your location, you may have the following rights:',
      ),
    ]),
    SiteList(<List<SiteSpan>>[
      <SiteSpan>[SiteSpan('Access your personal data')],
      <SiteSpan>[SiteSpan('Correct inaccurate data')],
      <SiteSpan>[SiteSpan('Request deletion of your data')],
      <SiteSpan>[SiteSpan('Object to processing of your data')],
      <SiteSpan>[SiteSpan('Data portability')],
    ]),
    SiteHeading('8. Children\'s Privacy'),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Our app is not directed to children under 13. We do not knowingly collect personal information from children under 13. If you believe we have collected information from a child under 13, please contact us immediately.',
      ),
    ]),
    SiteHeading('9. Third-Party Services'),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'To operate ChessEver we use the services listed below. Each provider has its own role and privacy practices. We do not sell your account information.',
      ),
    ]),
    SiteTable(
      columns: <String>['Service', 'Purpose', 'Data Shared'],
      // The provider links in the "Data Shared" column (rows over [rows]).
      cellSpans: <(int, int), List<SiteSpan>>{
        (3, 2): <SiteSpan>[
          SiteSpan(
            'Billing contact and payment information you submit to Stripe; customer and purchase identifiers and subscription status used to manage Premium access. ',
          ),
          SiteSpan('Privacy policy', href: 'https://stripe.com/privacy'),
        ],
        (4, 2): <SiteSpan>[
          SiteSpan(
            'Account email, user ID, app content you create, and account-linked AI conversations, replies, and feedback. ',
          ),
          SiteSpan('Privacy information', href: 'https://supabase.com/privacy'),
        ],
        (5, 2): <SiteSpan>[
          SiteSpan(
            'Messages, recent conversation history, app and chess screen context, retrieved evidence, and service metadata. ',
          ),
          SiteSpan(
            'Privacy policy',
            href: 'https://www.cloudflare.com/privacypolicy/',
          ),
        ],
        (6, 2): <SiteSpan>[
          SiteSpan(
            'Search queries derived from questions, source URLs, and service metadata. ',
          ),
          SiteSpan(
            'Privacy policy',
            href: 'https://www.tinyfish.ai/privacy-policy',
          ),
        ],
        (8, 2): <SiteSpan>[
          SiteSpan(
            'Google may receive your IP address, browser and device information, page address, and cookie or similar identifiers to deliver and measure ads. Ads may be personalized according to your consent choices and Google settings. See the ',
          ),
          SiteSpan(
            'Google Privacy Policy',
            href: 'https://policies.google.com/privacy',
          ),
          SiteSpan('.'),
        ],
        (12, 2): <SiteSpan>[
          SiteSpan(
            'When a YouTube player loads, YouTube receives your IP address, device and browser details, the page or app screen it is embedded in, and playback activity, under the ',
          ),
          SiteSpan(
            'Google Privacy Policy',
            href: 'https://policies.google.com/privacy',
          ),
          SiteSpan(
            '. ChessEver uses YouTube API Services to show these players.',
          ),
        ],
        (13, 2): <SiteSpan>[
          SiteSpan(
            'When a Twitch player loads, Twitch receives your IP address, device and browser details, the page it is embedded in, and playback activity, under the ',
          ),
          SiteSpan(
            'Twitch Privacy Notice',
            href: 'https://www.twitch.tv/p/legal/privacy-notice/',
          ),
          SiteSpan('.'),
        ],
        (14, 2): <SiteSpan>[
          SiteSpan(
            'When a Kick player loads, Kick receives your IP address, device and browser details, the page it is embedded in, and playback activity, under the ',
          ),
          SiteSpan(
            'Kick Privacy Policy',
            href: 'https://kick.com/privacy-policy',
          ),
          SiteSpan('.'),
        ],
      },
      rows: <List<String>>[
        <String>[
          'AppsFlyer',
          'Install and web attribution, deferred deep linking, affiliate / creator commission measurement',
          'Device identifiers (IDFA with consent, GAID, AppsFlyer ID), web attribution identifiers, install referrer, in-app and web events, subscription revenue',
        ],
        <String>[
          'Apple SKAdNetwork',
          'Privacy-preserving install attribution on iOS when IDFA is declined',
          'Aggregated, de-identified postbacks only — no personal data',
        ],
        <String>[
          'RevenueCat',
          'Subscription management and billing reconciliation with Apple / Google',
          'App user identifier, which may be linked to your ChessEver account, purchase tokens, and subscription status',
        ],
        <String>[
          'Stripe',
          'Website, direct-download desktop and Microsoft Store edition payments and customer billing portal',
          'Billing contact and payment information you submit to Stripe; customer and purchase identifiers and subscription status used to manage Premium access. Privacy policy',
        ],
        <String>[
          'Supabase',
          'Authentication and primary data store',
          'Account email, user ID, app content you create, and account-linked AI conversations, replies, and feedback. Privacy information',
        ],
        <String>[
          'Cloudflare, Inc. (Workers AI)',
          'AI answers and processing for chess knowledge retrieval',
          'Messages, recent conversation history, app and chess screen context, retrieved evidence, and service metadata. Privacy policy',
        ],
        <String>[
          'TinyFish Inc.',
          'Web search and source retrieval for research answers',
          'Search queries derived from questions, source URLs, and service metadata. Privacy policy',
        ],
        <String>[
          'Amplitude',
          'Product analytics (screen views, feature usage)',
          'Pseudonymous user ID, event names, non-identifying properties',
        ],
        <String>[
          'Google AdSense',
          'Advertising on website news articles, once enabled',
          'Google may receive your IP address, browser and device information, page address, and cookie or similar identifiers to deliver and measure ads. Ads may be personalized according to your consent choices and Google settings. See the Google Privacy Policy.',
        ],
        <String>[
          'Sentry',
          'Crash and error reporting',
          'Stack traces, device model, OS version, user ID',
        ],
        <String>[
          'OneSignal',
          'Push notifications for tournaments and favorite players',
          'Push token, device model, OS, language, notification preferences',
        ],
        <String>[
          'Apple & Google',
          'Sign-in, payment processing, app distribution',
          'Handled directly by Apple / Google under their own privacy policies',
        ],
        <String>[
          'YouTube (Google LLC)',
          'Embedded video player for tournament live streams chosen by event organizers',
          'When a YouTube player loads, YouTube receives your IP address, device and browser details, the page or app screen it is embedded in, and playback activity, under the Google Privacy Policy. ChessEver uses YouTube API Services to show these players.',
        ],
        <String>[
          'Twitch (Twitch Interactive, Inc.)',
          'Embedded video player for tournament live streams chosen by event organizers',
          'When a Twitch player loads, Twitch receives your IP address, device and browser details, the page it is embedded in, and playback activity, under the Twitch Privacy Notice.',
        ],
        <String>[
          'Kick (Kick Streaming Pty Ltd)',
          'Embedded video player for tournament live streams chosen by event organizers',
          'When a Kick player loads, Kick receives your IP address, device and browser details, the page it is embedded in, and playback activity, under the Kick Privacy Policy.',
        ],
      ],
    ),
    SiteHeading('Advertising choices', level: 3),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'When AdSense is enabled, visitors in the European Economic Area, the UK, and Switzerland can make advertising consent choices through Google\'s Privacy & messaging notice. You can also review Google\'s personalized ad controls in ',
      ),
      SiteSpan('My Ad Center', href: 'https://myadcenter.google.com/'),
      SiteSpan(
        '. We do not send your ChessEver account email or Google Sign-In profile to AdSense.',
      ),
    ]),
    SiteHeading('Embedded live-stream players', level: 3),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Tournament organizers can attach their own YouTube, Twitch or Kick live streams to an event. When you open a game from such an event on the website or in the desktop app, the stream plays in that provider\'s own embedded player, loaded from the provider. The player may start automatically on game pages; that means the provider receives the data listed above as soon as the page or screen loads, before you interact with the player. You can hide the player with its toolbar control, and it never loads while the panel is hidden or while the app window is not visible. The desktop app shows the same chessever.com player page inside its window, so the provider sees chessever.com as the embedding site. Where YouTube designates a video as made for kids, we load its player in YouTube\'s privacy-enhanced mode. We do not receive personal data from the providers about what you watch. ChessEver\'s use of YouTube API Services is also governed by the ',
      ),
      SiteSpan(
        'YouTube Terms of Service',
        href: 'https://www.youtube.com/t/terms',
      ),
      SiteSpan(' and the '),
      SiteSpan(
        'Google Privacy Policy',
        href: 'https://policies.google.com/privacy',
      ),
      SiteSpan('.'),
    ]),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'The app may also contain links to third-party websites (tournament pages, partner sites, etc.). We are not responsible for the privacy practices of those sites — please review their policies separately.',
      ),
    ]),
    SiteHeading('Widgets and browser extensions'),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'ChessEver’s browser extensions display content from our embedded widgets. Display preferences are stored locally on your device. The extension does not access the contents of other browser tabs or your browser’s history database.',
      ),
    ]),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'Loading a widget connects to ChessEver and service providers, including Cloudflare and providers of displayed images. These services receive connection information, including your IP address, to deliver content. Widget links may include referral or campaign information. When you open those links, the website practices described in this policy apply.',
      ),
    ]),
    SiteParagraph(<SiteSpan>[
      SiteSpan('For privacy questions, contact info@chessever.com.'),
    ]),
    SiteHeading('10. Changes to This Policy'),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'We may update this Privacy Policy from time to time. We will notify you of any changes by posting the new Privacy Policy on this page and updating the "Last updated" date.',
      ),
    ]),
    SiteHeading('11. Contact Us'),
    SiteParagraph(<SiteSpan>[
      SiteSpan(
        'If you have any questions about this Privacy Policy, please contact us at:',
      ),
    ]),
    SiteParagraph(<SiteSpan>[
      SiteSpan('info@chessever.com', href: 'mailto:info@chessever.com'),
    ]),
  ],
);
