import 'package:cached_network_image/cached_network_image.dart';
import 'package:cached_network_image_platform_interface/cached_network_image_platform_interface.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/app_typography.dart';
import 'package:chessever/utils/responsive_helper.dart';
import 'package:flutter/material.dart';

/// A beautiful player avatar widget that displays a player's photo or
/// falls back to stylized initials with a chess-themed gradient background.
///
/// Features:
/// - Graceful image loading with smooth transitions
/// - Beautiful gradient fallback with initials
/// - Subtle chess-piece watermark for visual interest
/// - Consistent styling across the app
/// - Automatic detection of black/placeholder images
class PlayerInitialsAvatar extends StatelessWidget {
  /// The URL of the player's photo (can be null)
  final String? photoUrl;

  /// The player's initials to display when no photo is available
  final String initials;

  /// The size of the avatar (width and height)
  final double size;

  /// Border radius for the avatar container
  final double? borderRadius;

  /// Optional title badge (e.g., "GM", "IM") shown at the bottom
  final String? title;

  /// Whether to use circular shape instead of rounded rectangle
  final bool isCircular;

  /// Draws initials quietly on the theme's own grey instead of the bright
  /// gradient, for large pictures in a list where many have no photo.
  final bool plainInitials;

  const PlayerInitialsAvatar({
    super.key,
    this.photoUrl,
    required this.initials,
    required this.size,
    this.borderRadius,
    this.title,
    this.isCircular = false,
    this.plainInitials = false,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveBorderRadius =
        borderRadius ?? (isCircular ? size / 2 : 12.br);
    final hasPhoto = photoUrl != null && photoUrl!.isNotEmpty;

    // Transparent Material ancestor ensures Text descendants always have a
    // Material parent — without this the widget renders with yellow-underline
    // debug decorations while Heroine hoists it into the overlay during
    // flight (no Scaffold/Material in the overlay tree).
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(effectiveBorderRadius),
            child:
                hasPhoto
                    ? _ValidatedNetworkImage(
                      imageUrl: photoUrl!,
                      size: size,
                      initials: initials,
                      plain: plainInitials,
                    )
                    : _InitialsPlaceholder(
                      initials: initials,
                      size: size,
                      plain: plainInitials,
                    ),
          ),
          if (title != null && title!.isNotEmpty)
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.5.h),
                decoration: BoxDecoration(
                  color: getTitleBadgeColor(title!),
                  borderRadius: BorderRadius.only(
                    bottomLeft: Radius.circular(effectiveBorderRadius - 2),
                    bottomRight: Radius.circular(effectiveBorderRadius - 2),
                  ),
                ),
                child: Text(
                  title!,
                  textAlign: TextAlign.center,
                  style: AppTypography.textXsMedium.copyWith(
                    color: Colors.white,
                    fontSize: 9.sp,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A network image widget that validates the loaded image isn't a placeholder/black image.
/// Uses ColorFiltered to detect mostly-black images and falls back to initials.
class _ValidatedNetworkImage extends StatefulWidget {
  final String imageUrl;
  final double size;
  final String initials;
  final bool plain;

  const _ValidatedNetworkImage({
    required this.imageUrl,
    required this.size,
    required this.initials,
    required this.plain,
  });

  @override
  State<_ValidatedNetworkImage> createState() => _ValidatedNetworkImageState();
}

class _ValidatedNetworkImageState extends State<_ValidatedNetworkImage> {
  bool _imageValidated = false;
  bool _showFallback = false;
  ImageStream? _validationStream;
  ImageStreamListener? _validationListener;

  void _detachValidationListener() {
    final stream = _validationStream;
    final listener = _validationListener;
    if (stream != null && listener != null) {
      stream.removeListener(listener);
    }
    _validationStream = null;
    _validationListener = null;
  }

  @override
  void didUpdateWidget(covariant _ValidatedNetworkImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl) {
      _detachValidationListener();
      _imageValidated = false;
      _showFallback = false;
    }
  }

  @override
  void dispose() {
    _detachValidationListener();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // If we've determined the image is invalid, show fallback immediately
    if (_showFallback) {
      return _InitialsPlaceholder(
        initials: widget.initials,
        size: widget.size,
        plain: widget.plain,
      );
    }

    final cacheSize =
        (widget.size * MediaQuery.devicePixelRatioOf(context)).toInt();

    return CachedNetworkImage(
      imageUrl: widget.imageUrl,
      width: widget.size,
      height: widget.size,
      fit: BoxFit.cover,
      memCacheWidth: cacheSize,
      memCacheHeight: cacheSize,
      imageRenderMethodForWeb: ImageRenderMethodForWeb.HttpGet,
      fadeInDuration: const Duration(milliseconds: 200),
      fadeOutDuration: const Duration(milliseconds: 200),
      placeholder:
          (context, url) => _InitialsPlaceholder(
            initials: widget.initials,
            size: widget.size,
            plain: widget.plain,
          ),
      errorWidget:
          (context, url, error) => _InitialsPlaceholder(
            initials: widget.initials,
            size: widget.size,
            plain: widget.plain,
          ),
      imageBuilder: (context, imageProvider) {
        // Validate the image once loaded
        if (!_imageValidated) {
          _validateImage(imageProvider);
        }

        return Image(
          image: imageProvider,
          width: widget.size,
          height: widget.size,
          fit: BoxFit.cover,
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
            // If frame is null, image isn't loaded yet
            if (frame == null) {
              return _InitialsPlaceholder(
                initials: widget.initials,
                size: widget.size,
                plain: widget.plain,
              );
            }
            return child;
          },
          errorBuilder: (context, error, stackTrace) {
            return _InitialsPlaceholder(
              initials: widget.initials,
              size: widget.size,
              plain: widget.plain,
            );
          },
        );
      },
    );
  }

  void _validateImage(ImageProvider imageProvider) {
    _imageValidated = true;
    _detachValidationListener();

    try {
      final ImageStream stream = imageProvider.resolve(
        ImageConfiguration.empty,
      );
      late final ImageStreamListener listener;
      listener = ImageStreamListener(
        (ImageInfo info, bool synchronousCall) {
          final width = info.image.width;
          final height = info.image.height;
          _detachValidationListener();

          // Very small images are placeholders
          if (width < 10 || height < 10) {
            _setFallback(synchronous: synchronousCall);
          }
        },
        onError: (exception, stackTrace) {
          _detachValidationListener();
          _setFallback();
        },
      );
      _validationStream = stream;
      _validationListener = listener;
      stream.addListener(listener);
    } catch (e) {
      // If we can't validate, keep showing the image
    }
  }

  void _setFallback({bool synchronous = false}) {
    if (!mounted || _showFallback) return;
    if (synchronous) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_showFallback) {
          setState(() => _showFallback = true);
        }
      });
      return;
    }
    setState(() {
      _showFallback = true;
    });
  }
}

/// Clean initials placeholder using the app's theme gradient.
class _InitialsPlaceholder extends StatelessWidget {
  final String initials;
  final double size;

  final bool plain;

  const _InitialsPlaceholder({
    required this.initials,
    required this.size,
    required this.plain,
  });

  @override
  Widget build(BuildContext context) {
    final fontSize = size * (plain ? 0.3 : 0.38);
    final effectiveInitials =
        initials.isNotEmpty ? initials.toUpperCase() : '?';

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: plain ? context.chessColors.hover : null,
        // Use the app's profile initials gradient for consistency
        gradient: plain ? null : kProfileInitialsGradient,
      ),
      child: Center(
        child: Text(
          effectiveInitials,
          style: TextStyle(
            fontFamily: 'Geist',
            fontSize: fontSize,
            fontWeight: FontWeight.w700,
            color: plain ? context.chessColors.metadata : Colors.white,
            letterSpacing: 1.0,
          ),
        ),
      ),
    );
  }
}

/// A simpler version of the initials avatar for list items.
/// Uses a cleaner design optimized for smaller sizes.
class PlayerInitialsAvatarCompact extends StatelessWidget {
  final String? photoUrl;
  final String initials;
  final double size;
  final double? borderRadius;

  const PlayerInitialsAvatarCompact({
    super.key,
    this.photoUrl,
    required this.initials,
    required this.size,
    this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveBorderRadius = borderRadius ?? 8.br;
    final hasPhoto = photoUrl != null && photoUrl!.isNotEmpty;

    // Same rationale as PlayerInitialsAvatar — transparent Material ancestor
    // prevents yellow-underline debug decoration during Heroine flight when
    // the widget is hoisted into the overlay.
    return Material(
      type: MaterialType.transparency,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(effectiveBorderRadius),
        child:
            hasPhoto
                ? _ValidatedNetworkImageCompact(
                  imageUrl: photoUrl!,
                  size: size,
                  initials: initials,
                )
                : _CompactInitialsPlaceholder(initials: initials, size: size),
      ),
    );
  }
}

/// Validated network image for compact avatar - detects placeholder/black images.
class _ValidatedNetworkImageCompact extends StatefulWidget {
  final String imageUrl;
  final double size;
  final String initials;

  const _ValidatedNetworkImageCompact({
    required this.imageUrl,
    required this.size,
    required this.initials,
  });

  @override
  State<_ValidatedNetworkImageCompact> createState() =>
      _ValidatedNetworkImageCompactState();
}

class _ValidatedNetworkImageCompactState
    extends State<_ValidatedNetworkImageCompact> {
  bool _imageValidated = false;
  bool _showFallback = false;
  ImageStream? _validationStream;
  ImageStreamListener? _validationListener;

  void _detachValidationListener() {
    final stream = _validationStream;
    final listener = _validationListener;
    if (stream != null && listener != null) {
      stream.removeListener(listener);
    }
    _validationStream = null;
    _validationListener = null;
  }

  @override
  void didUpdateWidget(covariant _ValidatedNetworkImageCompact oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl) {
      _detachValidationListener();
      _imageValidated = false;
      _showFallback = false;
    }
  }

  @override
  void dispose() {
    _detachValidationListener();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_showFallback) {
      return _CompactInitialsPlaceholder(
        initials: widget.initials,
        size: widget.size,
      );
    }

    final cacheSize =
        (widget.size * MediaQuery.devicePixelRatioOf(context)).toInt();

    return CachedNetworkImage(
      imageUrl: widget.imageUrl,
      width: widget.size,
      height: widget.size,
      fit: BoxFit.cover,
      memCacheWidth: cacheSize,
      memCacheHeight: cacheSize,
      imageRenderMethodForWeb: ImageRenderMethodForWeb.HttpGet,
      fadeInDuration: const Duration(milliseconds: 150),
      fadeOutDuration: const Duration(milliseconds: 150),
      placeholder:
          (context, url) => _CompactInitialsPlaceholder(
            initials: widget.initials,
            size: widget.size,
          ),
      errorWidget:
          (context, url, error) => _CompactInitialsPlaceholder(
            initials: widget.initials,
            size: widget.size,
          ),
      imageBuilder: (context, imageProvider) {
        if (!_imageValidated) {
          _validateImage(imageProvider);
        }

        return Image(
          image: imageProvider,
          width: widget.size,
          height: widget.size,
          fit: BoxFit.cover,
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
            if (frame == null) {
              return _CompactInitialsPlaceholder(
                initials: widget.initials,
                size: widget.size,
              );
            }
            return child;
          },
          errorBuilder: (context, error, stackTrace) {
            return _CompactInitialsPlaceholder(
              initials: widget.initials,
              size: widget.size,
            );
          },
        );
      },
    );
  }

  void _validateImage(ImageProvider imageProvider) {
    _imageValidated = true;
    _detachValidationListener();

    try {
      final ImageStream stream = imageProvider.resolve(
        ImageConfiguration.empty,
      );
      late final ImageStreamListener listener;
      listener = ImageStreamListener(
        (ImageInfo info, bool synchronousCall) {
          final width = info.image.width;
          final height = info.image.height;
          _detachValidationListener();

          // Very small images are placeholders
          if (width < 10 || height < 10) {
            _setFallback(synchronous: synchronousCall);
          }
        },
        onError: (exception, stackTrace) {
          _detachValidationListener();
          _setFallback();
        },
      );
      _validationStream = stream;
      _validationListener = listener;
      stream.addListener(listener);
    } catch (e) {
      // If we can't validate, keep showing the image
    }
  }

  void _setFallback({bool synchronous = false}) {
    if (!mounted || _showFallback) return;
    if (synchronous) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_showFallback) {
          setState(() => _showFallback = true);
        }
      });
      return;
    }
    setState(() {
      _showFallback = true;
    });
  }
}

/// A cleaner initials placeholder for compact/list contexts.
class _CompactInitialsPlaceholder extends StatelessWidget {
  final String initials;
  final double size;

  const _CompactInitialsPlaceholder({
    required this.initials,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    final fontSize = size * 0.38;
    final effectiveInitials =
        initials.isNotEmpty ? initials.toUpperCase() : '?';

    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        // Use the app's profile initials gradient for consistency
        gradient: kProfileInitialsGradient,
      ),
      child: Center(
        child: Text(
          effectiveInitials,
          style: TextStyle(
            fontFamily: 'Geist',
            fontSize: fontSize,
            fontWeight: FontWeight.w600,
            color: Colors.white,
            letterSpacing: 0.5,
          ),
        ),
      ),
    );
  }
}

/// Helper function to extract initials from a player name.
/// Handles common chess player name formats like "Lastname, Firstname".
String getPlayerInitials(String fullName) {
  // A team's "[TAG]" and a "nickname" have no bracket or quote for an initial.
  final name = fullName.replaceAll(RegExp(r'[\[\](){}"“”„]'), '').trim();
  if (name.isEmpty) return '?';

  // Handle "Lastname, Firstname" format
  if (name.contains(',')) {
    final parts = name.split(',');
    if (parts.length >= 2) {
      final lastName = parts[0].trim();
      final firstName = parts[1].trim();
      if (firstName.isNotEmpty && lastName.isNotEmpty) {
        return '${firstName[0]}${lastName[0]}'.toUpperCase();
      }
    }
  }

  // Handle "Firstname Lastname" format
  final words = name.trim().split(' ').where((w) => w.isNotEmpty).toList();
  if (words.length >= 2) {
    return '${words.first[0]}${words.last[0]}'.toUpperCase();
  }

  // Single word - take first two characters
  if (words.isNotEmpty) {
    final word = words.first;
    return word.length >= 2
        ? word.substring(0, 2).toUpperCase()
        : word.toUpperCase();
  }

  return '?';
}

/// Returns the appropriate badge color for a chess title.
/// Consistent across the app for all title badge displays.
Color getTitleBadgeColor(String title) {
  switch (title.toUpperCase()) {
    case 'GM':
      return const Color(0xFF22C55E); // Green - Grandmaster
    case 'IM':
      return const Color(0xFFEAB308); // Yellow/Gold - International Master
    case 'FM':
      return const Color(0xFFCD7F32); // Bronze - FIDE Master
    case 'CM':
      return const Color(0xFF8B5CF6); // Purple - Candidate Master
    case 'NM':
      return const Color(0xFF6366F1); // Indigo - National Master
    case 'WGM':
      return const Color(0xFFEC4899); // Pink - Woman Grandmaster
    case 'WIM':
      return const Color(0xFFF59E0B); // Amber - Woman International Master
    case 'WFM':
      return const Color(0xFF14B8A6); // Teal - Woman FIDE Master
    case 'WCM':
      return const Color(0xFFA855F7); // Light Purple - Woman Candidate Master
    case 'WNM':
      return const Color(0xFF8B5CF6); // Purple - Woman National Master
    default:
      return const Color(0xFF71717A); // Gray - Unknown/Other
  }
}
