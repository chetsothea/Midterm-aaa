import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../data/models/phone.dart';
import '../hooks/favorites.dart';
import 'common.dart';
import 'motion.dart';
import 'effects.dart';
import 'ux.dart';
import '../hooks/language.dart';
import 'cart_flight.dart';
import 'reviews.dart';
import '../theme/app_theme.dart';

const _orange = Color(0xFF3D7BFF);
const _discountRed = Color(0xFFFF453A);
Color get _navy => AppColors.text;

// "%33.33", "%20" — at most 2 decimals, no trailing zeros
String discountLabel(double percent) {
  final text = percent.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  return '%$text';
}

// The red "%10" pill shown on top of a discounted phone's picture
class DiscountBadge extends StatelessWidget {
  final double percent;
  final double fontSize;

  const DiscountBadge({super.key, required this.percent, this.fontSize = 12});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: _discountRed,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        discountLabel(percent),
        style: TextStyle(
          color: Colors.white,
          fontSize: fontSize,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}

// Store card: image with discount badge, name, price / old price,
// condition + stock chips, and the cart and ♥ buttons.
class ProductCard extends StatelessWidget {
  final Phone phone;
  final VoidCallback onTap;
  final VoidCallback onAddToCart;
  // Ties the picture to the detail page's, so it flies there when tapped.
  // Unique per place: the same phone can be on the page twice (deals and the list).
  final Object? heroTag;

  const ProductCard({
    this.heroTag,
    super.key,
    required this.phone,
    required this.onTap,
    required this.onAddToCart,
  });

  @override
  Widget build(BuildContext context) {
    final outOfStock = phone.stock <= 0;
    final picture = _CardImage(phone: phone);
    // The picture's place on screen, where the add-to-cart flight lifts off
    BuildContext? pictureContext;
    return DecoratedBox(
      // A white card with a hairline border and a soft, wide navy shadow
      decoration: BoxDecoration(
        color: AppColors.glass,
        borderRadius: BorderRadius.circular(AppRadius.xxl),
        border: Border.all(color: AppColors.glassEdge),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadow,
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.xxl),
        ),
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The picture sits on its own rounded, tinted tile inside the card,
              // with the sale % on its top-left and the ♥ on its top-right
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Builder(
                          builder: (context) {
                            pictureContext = context;
                            return heroTag == null
                                ? picture
                                : Hero(
                                    tag: heroTag!,
                                    // The phone hovers above its tile
                                    child: Floating(height: 5, child: picture),
                                  );
                          },
                        ),
                        if (phone.hasDiscount)
                          Positioned(
                            top: 8,
                            left: 8,
                            child: Pulse(
                              child: DiscountBadge(
                                percent: phone.discountPercent,
                              ),
                            ),
                          ),
                        Positioned(
                          top: 6,
                          right: 6,
                          child: _FavoriteButton(phoneId: phone.id),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Brand on the left, ★ rating on the right (when reviewed)
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            phone.brand.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              letterSpacing: 1.1,
                              fontWeight: FontWeight.w700,
                              color: AppColors.muted,
                            ),
                          ),
                        ),
                        RatingChip(phone: phone),
                      ],
                    ),
                    const SizedBox(height: 2),
                    SizedBox(
                      height: 38, // always 2 lines tall so cards line up
                      child: Text(
                        phone.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          height: 1.3,
                          // The shop's dark navy, like the section titles
                          color: AppColors.text,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _InfoChip(
                          icon: Icons.check,
                          label: tr(
                            phone.condition,
                          ), // "New" / "Used" follow the language; "98%" stays
                          color: const Color(0xFF30D158),
                        ),
                        _InfoChip(
                          icon: Icons.inventory_2_outlined,
                          label: outOfStock
                              ? tr('អស់ស្តុក')
                              : trf(
                                  'នៅសល់ ${phone.stock}',
                                  '${phone.stock} in stock',
                                ),
                          color: outOfStock
                              ? Colors.red
                              : const Color(0xFF2563EB),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    // Price on the left, a round add-to-cart button on the right
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (phone.hasDiscount)
                                Text(
                                  money(
                                    phone.oldPrice!,
                                  ).replaceFirst('.00', ''),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppColors.muted,
                                    decoration: TextDecoration.lineThrough,
                                  ),
                                ),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  money(phone.price).replaceFirst('.00', ''),
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 18,
                                    color: phone.hasDiscount
                                        ? _discountRed
                                        : _navy,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        PressScale(
                          child: SizedBox(
                            width: 42,
                            height: 42,
                            child: FilledButton(
                              onPressed: outOfStock
                                  ? null
                                  : () {
                                      // If the add goes through, a thumbnail
                                      // flies from the picture into the cart
                                      final from = pictureContext;
                                      if (from != null) {
                                        CartFlight.prepare(
                                          from,
                                          phone.imageUrl,
                                        );
                                      }
                                      onAddToCart();
                                    },
                              style: FilledButton.styleFrom(
                                backgroundColor: _orange,
                                padding: EdgeInsets.zero,
                                elevation: 3,
                                shadowColor: _orange.withValues(alpha: 0.5),
                                shape: const CircleBorder(),
                              ),
                              child: Icon(
                                Icons.shopping_cart,
                                size: 20,
                                semanticLabel: trf(
                                  'ដាក់ក្នុង Cart',
                                  'Add to cart',
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// How long each colour stays on a store card
const cardColorInterval = Duration(seconds: 3);

// The cross-fade between two colours
const cardCrossFade = Duration(milliseconds: 350);

// Loads a picture into the image cache (tests swap this out, since pictures
// can't download there)
Future<void> Function(ImageProvider, BuildContext) cardImagePreload =
    _preloadOrThrow;

// precacheImage, but a picture that can't load is an error for the card to
// handle (it skips that colour) rather than one reported to the whole app
Future<void> _preloadOrThrow(ImageProvider image, BuildContext context) async {
  Object? failure;
  await precacheImage(image, context, onError: (error, _) => failure = error);
  if (failure != null) throw failure!;
}

// Each card's first change comes after a random 0–1.5 s, so the cards of a
// list don't all change at the same moment (tests make it fixed)
int Function() cardCycleOffsetMs = () => Random().nextInt(1500);

// The picture of each colour in turn, cross-fading from one to the next.
// Every colour's picture is built once and stays mounted, stacked on top of
// each other; a change only animates their opacity, so no picture is ever
// re-created or re-downloaded mid-change (that made the card blink).
// A phone with one picture just shows it.
class _CardImage extends StatefulWidget {
  final Phone phone;

  const _CardImage({required this.phone});

  @override
  State<_CardImage> createState() => _CardImageState();
}

class _CardImageState extends State<_CardImage>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  // At most this many colours cycle (each one is a decoded picture in memory)
  static const _maxColours = 6;

  Timer? _start;
  Timer? _timer;
  int _index = 0;
  int _previous = 0; // the colour fading out
  // 0 → 1 over one cross-fade; drives the pictures' own opacity
  late final AnimationController _fade;
  // The colour coming in rises quickly, the one going out stays until late,
  // so the phone never looks see-through mid-change
  late final CurvedAnimation _fadeIn;
  late final CurvedAnimation _fadeOut;
  late final Animation<double> _fadingOut;
  bool _preloaded = false;
  bool _foreground = true;
  // Pictures that are in the cache; the card only moves to those
  final Set<String> _ready = {};

  // Each picture once, in the order of the colours
  List<String> get _urls {
    final phone = widget.phone;
    final urls = phone.colors
        .map(phone.imageFor)
        .where((u) => u.isNotEmpty)
        .toSet()
        .take(_maxColours);
    return urls.isEmpty ? [phone.imageUrl] : urls.toList();
  }

  // The copy the card shows (a small WebP); the same provider is preloaded
  // and drawn, so the preload really fills the cache the Image reads from
  static ImageProvider _provider(String url) {
    final picture = NetworkImage(sizedImageUrl(url, 500));
    return kIsWeb ? picture : ResizeImage(picture, width: 500);
  }

  @override
  void initState() {
    super.initState();
    _fade = AnimationController(vsync: this, duration: cardCrossFade)
      ..value = 1;
    _fadeIn = CurvedAnimation(parent: _fade, curve: Curves.easeOut);
    _fadeOut = CurvedAnimation(parent: _fade, curve: Curves.easeIn);
    _fadingOut = ReverseAnimation(_fadeOut);
    WidgetsBinding.instance.addObserver(this);
    // One timer per card, started after a random offset, cancelled in dispose
    _start = Timer(Duration(milliseconds: cardCycleOffsetMs()), () {
      _timer = Timer.periodic(cardColorInterval, (_) => _next());
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_preloaded) {
      _preloaded = true;
      _preloadAll();
    }
  }

  // Every colour's picture into the cache as soon as the card appears
  Future<void> _preloadAll() async {
    for (final url in _urls) {
      if (url.startsWith('asset:')) {
        _ready.add(url);
        continue;
      }
      try {
        await cardImagePreload(_provider(url), context);
        _ready.add(url);
      } catch (_) {
        // That colour won't load: the card skips it
      }
      if (!mounted) return;
    }
  }

  // Paused while the app is in the background
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
  }

  // On screen at all (a card scrolled out of a row doesn't change)
  bool get _onScreen {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return false;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    return rect.overlaps(Offset.zero & MediaQuery.sizeOf(context));
  }

  void _next() {
    final urls = _urls;
    if (!mounted || urls.length < 2 || !_foreground) return;
    // Not while another page covers the store, nor off screen
    if (!TickerMode.valuesOf(context).enabled || !_onScreen) return;
    // The next colour whose picture is already loaded
    for (var step = 1; step < urls.length; step++) {
      final i = (_index + step) % urls.length;
      if (_ready.contains(urls[i])) {
        setState(() {
          _previous = _index;
          _index = i;
        });
        _fade.forward(from: 0);
        return;
      }
    }
  }

  // Fading in, fading out, or hidden
  Animation<double> _opacityOf(int i, int current, int count) {
    if (count == 1) return const AlwaysStoppedAnimation(1);
    if (i == current) return _fadeIn;
    if (i == _previous % count && _previous % count != current) {
      return _fadingOut;
    }
    return const AlwaysStoppedAnimation(0);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _start?.cancel();
    _timer?.cancel();
    _fadeIn.dispose();
    _fadeOut.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const placeholder = Center(
      child: Icon(Icons.phone_android, size: 64, color: Colors.grey),
    );
    final urls = _urls;
    final current = _index % urls.length;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.surfaceHigh, AppColors.tileLow],
        ),
      ),
      child: urls.first.isEmpty
          ? placeholder
          // contain + padding: the whole phone shows, never cropped by the card.
          // The tile keeps its size whatever is loading.
          : Padding(
              padding: const EdgeInsets.all(14),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  for (var i = 0; i < urls.length; i++)
                    // Same key, same place: never rebuilt from scratch
                    KeyedSubtree(
                      key: ValueKey(urls[i]),
                      child: urls[i].startsWith('asset:')
                          // Mock mode's pictures are bundled with the app
                          ? Image.asset(
                              urls[i].substring(6),
                              fit: BoxFit.contain,
                              opacity: _opacityOf(i, current, urls.length),
                              errorBuilder: (_, _, _) => placeholder,
                            )
                          : Image(
                              // A small WebP copy (≈20KB instead of ≈500KB)
                              image: _provider(urls[i]),
                              fit: BoxFit.contain,
                              gaplessPlayback: true,
                              // Opacity applied while drawing the picture (no
                              // extra layer, which on the web left empty frames)
                              opacity: _opacityOf(i, current, urls.length),
                              errorBuilder: (_, _, _) => i == 0
                                  ? placeholder
                                  : const SizedBox.shrink(),
                            ),
                    ),
                ],
              ),
            ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _InfoChip({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 3),
          // Shrinks with "…" instead of overflowing on narrow phones
          // Rolls to the new number when the live refresh changes the stock
          Flexible(
            child: RollingText(
              label,
              style: TextStyle(fontSize: 11, color: color),
            ),
          ),
        ],
      ),
    );
  }
}

class _FavoriteButton extends StatelessWidget {
  final int phoneId;

  const _FavoriteButton({required this.phoneId});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Favorites.instance,
      builder: (context, _) {
        final liked = Favorites.instance.contains(phoneId);
        // A small white disc floating on the picture's corner
        return PressScale(
          scale: 0.8,
          child: Material(
            color: AppColors.glass,
            shape: const CircleBorder(),
            elevation: 2,
            shadowColor: AppColors.shadow,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () {
                Haptics.tap();
                Favorites.instance.toggle(phoneId);
              },
              child: SizedBox(
                width: 36,
                height: 36,
                // A liked heart pops bigger and settles; un-liking just shrinks back
                child: AnimatedScale(
                  scale: liked ? 1.15 : 1,
                  duration: Motion.slow,
                  curve: liked ? Curves.elasticOut : Curves.easeOut,
                  child: Icon(
                    liked ? Icons.favorite : Icons.favorite_border,
                    size: 19,
                    color: _discountRed,
                    semanticLabel: liked ? 'Unlike' : 'Like',
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
