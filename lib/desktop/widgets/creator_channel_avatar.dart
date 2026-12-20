import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

import 'package:chessever/desktop/services/desktop_env.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/theme/app_theme.dart';

typedef ChannelPortrait = ({String image, String channel});

// Skip the directory request for unrelated player profiles. The edge function
// checks the current published owner before returning a reviewed channel.
const reviewedYouTubePlayers = <String>{
  '146960',
  '172545',
  '307424',
  '310743',
  '501808',
  '613584',
  '628026',
  '629030',
  '656410',
  '704954',
  '716405',
  '801348',
  '802980',
  '805378',
  '825506',
  '861731',
  '936618',
  '1090500',
  '1127950',
  '1187694',
  '1209477',
  '2005352',
  '2007347',
  '2018616',
  '2031280',
  '2045150',
  '2055961',
  '2056674',
  '2060353',
  '2061600',
  '2104377',
  '2105446',
  '2117568',
  '2209420',
  '2503999',
  '2847057',
  '2923394',
  '3204731',
  '3210774',
  '3220486',
  '3221679',
  '3301346',
  '3335305',
  '3902048',
  '4148584',
  '4153472',
  '4209460',
  '4244125',
  '4537351',
  '4627130',
  '4918665',
  '5041350',
  '5079128',
  '5084768',
  '5100305',
  '5104742',
  '5105099',
  '5203660',
  '6311032',
  '6373623',
  '6398073',
  '6504779',
  '9060596',
  '10604499',
  '10626433',
  '12348740',
  '12373486',
  '12507440',
  '12509892',
  '12531057',
  '12573990',
  '13303554',
  '13514563',
  '14116553',
  '14116740',
  '14139642',
  '14165341',
  '14306514',
  '14327023',
  '14515555',
  '22267565',
  '22274758',
  '24106160',
  '24520470',
  '25047400',
  '25911147',
  '26094290',
  '28556720',
  '30935016',
  '32765231',
  '34662120',
  '39927717',
  '39955613',
  '39996050',
  '45024200',
  '46691995',
  '54264758',
  '527032787',
  '534027394',
  '558097813',
  '651008653',
};

Map<String, ChannelPortrait> parseChannelPortraits(Object? data) {
  final portraits = <String, ChannelPortrait>{};
  if (data is! Map<String, dynamic>) return portraits;
  for (final entry in data.entries) {
    if (!reviewedYouTubePlayers.contains(entry.key)) continue;
    if (entry.value case {
      'channel': final String channel,
      'image': final String image,
    }) {
      if (!RegExp(r'^UC[\w-]{22}$').hasMatch(channel)) continue;
      final url = Uri.tryParse(image);
      if (url == null ||
          url.scheme != 'https' ||
          url.userInfo.isNotEmpty ||
          url.hasPort ||
          !const {
            'yt3.googleusercontent.com',
            'yt3.ggpht.com',
          }.contains(url.host)) {
        continue;
      }
      portraits[entry.key] = (
        image: image,
        channel: 'https://www.youtube.com/channel/$channel',
      );
    }
  }
  return portraits;
}

/// [image] (a YouTube channel photo, served at 800 px) at [size] logical
/// pixels: twice that, for sharp edges on a Retina display, and at least 48.
/// Google's photo host draws any `=sN` size; a URL without one is unchanged.
String sizedChannelPortrait(String image, double size) {
  final pixels = (size * 2).ceil().clamp(48, 800);
  return image.replaceFirst(RegExp(r'=s\d+(?=-|$)'), '=s$pixels');
}

// One request per app session, refreshed on long-lived screens. The server
// resolves the entire roster in batches. No YouTube key or saved image here.
final channelPortraitsProvider = FutureProvider<Map<String, ChannelPortrait>>((
  ref,
) async {
  final base = DesktopEnv.maybeGet('SUPABASE_URL');
  final key = DesktopEnv.maybeGet('SUPABASE_ANON_KEY');
  if (base == null || base.isEmpty || key == null || key.isEmpty) {
    return const {};
  }
  var disposed = false;
  ref.onDispose(() => disposed = true);
  Map<String, ChannelPortrait> photos = const {};
  try {
    final response = await http
        .get(
          Uri.parse('$base/functions/v1/creator-youtube-avatars'),
          headers: {'apikey': key},
        )
        .timeout(const Duration(seconds: 12));
    if (response.statusCode == 200) {
      photos = parseChannelPortraits(jsonDecode(response.body));
    }
  } on Exception {
    // Optional channel art must never block the directory or the player.
  }
  if (!disposed) {
    final timer = Timer(
      photos.isEmpty ? const Duration(minutes: 5) : const Duration(hours: 6),
      ref.invalidateSelf,
    );
    ref.onDispose(timer.cancel);
  }
  return photos;
});

class CreatorChannelAvatar extends ConsumerWidget {
  const CreatorChannelAvatar({
    super.key,
    required this.id,
    required this.name,
    required this.size,
    required this.radius,
    required this.placeholder,
    required this.onLink,
    this.storageUrl,
  });
  final String id;
  final String name;
  final double size;
  final double radius;
  final Widget placeholder;
  final ValueChanged<String> onLink;
  final String? storageUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final portrait = ref.watch(
      channelPortraitsProvider.select((data) => data.asData?.value[id]),
    );
    Widget channelImage() {
      if (portrait == null) return placeholder;
      return Image.network(
        sizedChannelPortrait(portrait.image, size),
        fit: BoxFit.cover,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => placeholder,
        frameBuilder: (_, image, frame, _) {
          if (frame == null) return placeholder;
          return DesktopTooltip(
            message: 'View $name on YouTube',
            child: DesktopKeyboardAction(
              label: '$name · YouTube channel photo. Open YouTube channel',
              focusRingRadius: radius,
              onPress: () => onLink(portrait.channel),
              child: Stack(
                fit: StackFit.expand,
                clipBehavior: Clip.none,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(radius),
                    child: image,
                  ),
                  // Google's unmodified 12px YouTube Data API icon.
                  Positioned(
                    right: -3,
                    bottom: -2,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: context.chessColors.hover,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: Image.asset(
                          'assets/svgs/youtube_avatar_source.png',
                          width: 18,
                          height: 12,
                          excludeFromSemantics: true,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    }

    final stored = storageUrl;
    return SizedBox.square(
      dimension: size,
      child:
          stored == null
              ? channelImage()
              : Image.network(
                stored,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
                frameBuilder:
                    (_, image, frame, _) =>
                        frame == null
                            ? placeholder
                            : ClipRRect(
                              borderRadius: BorderRadius.circular(radius),
                              child: image,
                            ),
                errorBuilder: (_, _, _) => channelImage(),
              ),
    );
  }
}
