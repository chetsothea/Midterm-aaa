import 'package:flutter/material.dart';
import '../data/models/phone.dart';
import '../hooks/language.dart';
import '../theme/app_theme.dart';
import 'common.dart';
import 'ux.dart';

// The order of the phone grid
enum PhoneSort { recommended, priceLow, priceHigh, newest, topRated }

// What the customer narrowed the phone grid to: some brands, a price range,
// storage and RAM sizes, new or used, and the order. Empty sets / null
// bounds mean "any".
class ProductFilter {
  final Set<String> brands;
  final double? minPrice;
  final double? maxPrice;
  final Set<String> storages;
  final Set<String> rams;
  final bool? used; // null: both, false: new only, true: used only
  final PhoneSort sort;

  const ProductFilter({
    this.brands = const {},
    this.minPrice,
    this.maxPrice,
    this.storages = const {},
    this.rams = const {},
    this.used,
    this.sort = PhoneSort.recommended,
  });

  static const none = ProductFilter();

  bool get isActive =>
      brands.isNotEmpty ||
      storages.isNotEmpty ||
      rams.isNotEmpty ||
      used != null ||
      minPrice != null ||
      maxPrice != null ||
      sort != PhoneSort.recommended;

  // How many kinds of limit are set, for the badge on the filter button
  int get count =>
      (brands.isNotEmpty ? 1 : 0) +
      (storages.isNotEmpty ? 1 : 0) +
      (rams.isNotEmpty ? 1 : 0) +
      (used != null ? 1 : 0) +
      (minPrice != null || maxPrice != null ? 1 : 0) +
      (sort != PhoneSort.recommended ? 1 : 0);

  static bool isUsed(Phone phone) =>
      phone.condition.trim().toLowerCase() != 'new';

  // Every size a phone comes in (its options, or its single size)
  static Set<String> storagesOf(Phone phone) => {
    for (final o in phone.storageOptions) o.storage,
    if (phone.storageOptions.isEmpty && phone.storage.isNotEmpty) phone.storage,
  };

  bool matches(Phone phone) {
    if (brands.isNotEmpty && !brands.contains(phone.brand)) return false;
    if (minPrice != null && phone.price < minPrice!) return false;
    if (maxPrice != null && phone.price > maxPrice!) return false;
    if (storages.isNotEmpty &&
        storagesOf(phone).intersection(storages).isEmpty) {
      return false;
    }
    if (rams.isNotEmpty && !rams.contains(phone.ram)) return false;
    if (used != null && isUsed(phone) != used) return false;
    return true;
  }

  List<Phone> apply(List<Phone> phones) {
    if (!isActive) return phones;
    final shown = phones.where(matches).toList();
    // Sold-out phones stay last whatever the order
    int byStock(Phone a, Phone b) =>
        (a.stock > 0 ? 0 : 1).compareTo(b.stock > 0 ? 0 : 1);
    final Comparator<Phone>? order = switch (sort) {
      PhoneSort.recommended => null,
      PhoneSort.priceLow => (a, b) => a.price.compareTo(b.price),
      PhoneSort.priceHigh => (a, b) => b.price.compareTo(a.price),
      PhoneSort.newest => (a, b) => b.id.compareTo(a.id),
      PhoneSort.topRated => (a, b) {
        final stars = b.ratingAverage.compareTo(a.ratingAverage);
        return stars != 0 ? stars : b.ratingCount.compareTo(a.ratingCount);
      },
    };
    if (order == null) return shown;
    // Ties keep the shop's order (List.sort alone isn't stable)
    final place = {for (var i = 0; i < shown.length; i++) shown[i].id: i};
    return shown..sort((a, b) {
      final stock = byStock(a, b);
      if (stock != 0) return stock;
      final first = order(a, b);
      return first != 0 ? first : place[a.id]!.compareTo(place[b.id]!);
    });
  }

  static String sortLabel(PhoneSort sort) => switch (sort) {
    PhoneSort.recommended => trf('ណែនាំ', 'Recommended'),
    PhoneSort.priceLow => trf('តម្លៃ ទាប → ខ្ពស់', 'Price: low to high'),
    PhoneSort.priceHigh => trf('តម្លៃ ខ្ពស់ → ទាប', 'Price: high to low'),
    PhoneSort.newest => trf('ថ្មីបំផុត', 'Newest'),
    PhoneSort.topRated => trf('ពិន្ទុខ្ពស់', 'Top rated'),
  };
}

// The tune button with a small blue number when a filter is on
class FilterButton extends StatelessWidget {
  final ProductFilter filter;
  final VoidCallback onPressed;

  const FilterButton({
    super.key,
    required this.filter,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: trf('តម្រង', 'Filter'),
      onPressed: onPressed,
      icon: Badge(
        isLabelVisible: filter.isActive,
        label: Text('${filter.count}'),
        child: Icon(
          Icons.tune_rounded,
          color: filter.isActive ? AppColors.accent : AppColors.textSoft,
        ),
      ),
    );
  }
}

// Bottom sheet to pick brands, a price range and storage sizes, built from
// the phones on the page. Resolves to the new filter, or null when dismissed.
Future<ProductFilter?> showProductFilter(
  BuildContext context, {
  required List<Phone> phones,
  required ProductFilter current,
}) {
  return showModalBottomSheet<ProductFilter>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _FilterSheet(phones: phones, current: current),
  );
}

class _FilterSheet extends StatefulWidget {
  final List<Phone> phones;
  final ProductFilter current;

  const _FilterSheet({required this.phones, required this.current});

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late final Set<String> _brands = {...widget.current.brands};
  late final Set<String> _storages = {...widget.current.storages};
  late final Set<String> _rams = {...widget.current.rams};
  late bool? _used = widget.current.used;
  late PhoneSort _sort = widget.current.sort;
  late double _lowest = 0, _highest = 0;
  late RangeValues _range;

  @override
  void initState() {
    super.initState();
    final prices = widget.phones.map((p) => p.price).toList();
    _lowest = prices.isEmpty ? 0 : prices.reduce((a, b) => a < b ? a : b);
    _highest = prices.isEmpty ? 0 : prices.reduce((a, b) => a > b ? a : b);
    if (_highest <= _lowest) _highest = _lowest + 1;
    _range = RangeValues(
      (widget.current.minPrice ?? _lowest).clamp(_lowest, _highest),
      (widget.current.maxPrice ?? _highest).clamp(_lowest, _highest),
    );
  }

  List<String> get _allBrands =>
      widget.phones
          .map((p) => p.brand)
          .where((b) => b.isNotEmpty)
          .toSet()
          .toList()
        ..sort();

  // Sizes in a sensible order: 64GB, 128GB, 256GB, 512GB, 1TB
  List<String> get _allStorages {
    int size(String s) {
      final n = int.tryParse(RegExp(r'\d+').firstMatch(s)?.group(0) ?? '') ?? 0;
      return s.toUpperCase().contains('TB') ? n * 1024 : n;
    }

    return {
      for (final p in widget.phones) ...ProductFilter.storagesOf(p),
    }.toList()..sort((a, b) => size(a).compareTo(size(b)));
  }

  // 4GB, 6GB, 8GB, 12GB ...
  List<String> get _allRams =>
      {
        for (final p in widget.phones)
          if (p.ram.isNotEmpty) p.ram,
      }.toList()..sort(
        (a, b) => (int.tryParse(RegExp(r'\d+').stringMatch(a) ?? '') ?? 0)
            .compareTo(int.tryParse(RegExp(r'\d+').stringMatch(b) ?? '') ?? 0),
      );

  // New / used only offered when the shop has both
  bool get _hasBoth =>
      widget.phones.any(ProductFilter.isUsed) &&
      widget.phones.any((p) => !ProductFilter.isUsed(p));

  ProductFilter get _result => ProductFilter(
    brands: _brands,
    storages: _storages,
    rams: _rams,
    used: _used,
    sort: _sort,
    minPrice: _range.start > _lowest ? _range.start : null,
    maxPrice: _range.end < _highest ? _range.end : null,
  );

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w800,
        color: AppColors.text,
      ),
    ),
  );

  Widget _chips(List<String> options, Set<String> picked) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final option in options)
        FilterChip(
          label: Text(option),
          selected: picked.contains(option),
          showCheckmark: false,
          selectedColor: AppColors.accent,
          labelStyle: TextStyle(
            color: picked.contains(option) ? Colors.white : AppColors.text,
            fontWeight: FontWeight.w600,
          ),
          onSelected: (on) {
            Haptics.tap();
            setState(() => on ? picked.add(option) : picked.remove(option));
          },
        ),
    ],
  );

  // One choice among several (order, new / used)
  Widget _choices<T>(
    List<(T, String)> options,
    T picked,
    ValueChanged<T> pick,
  ) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final (value, label) in options)
        ChoiceChip(
          label: Text(label),
          selected: value == picked,
          showCheckmark: false,
          selectedColor: AppColors.accent,
          labelStyle: TextStyle(
            color: value == picked ? Colors.white : AppColors.text,
            fontWeight: FontWeight.w600,
          ),
          onSelected: (_) {
            Haptics.tap();
            setState(() => pick(value));
          },
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final matches = _result.apply(widget.phones).length;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    trf('តម្រង', 'Filter'),
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: AppColors.text,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    _brands.clear();
                    _storages.clear();
                    _rams.clear();
                    _used = null;
                    _sort = PhoneSort.recommended;
                    _range = RangeValues(_lowest, _highest);
                  }),
                  child: Text(trf('សម្អាត', 'Reset')),
                ),
              ],
            ),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _heading(trf('តម្រៀប', 'Sort by')),
                    _choices<PhoneSort>(
                      [
                        for (final s in PhoneSort.values)
                          (s, ProductFilter.sortLabel(s)),
                      ],
                      _sort,
                      (s) => _sort = s,
                    ),
                    if (_allBrands.isNotEmpty) ...[
                      _heading(trf('ម៉ាក', 'Brand')),
                      _chips(_allBrands, _brands),
                    ],
                    _heading(trf('តម្លៃ', 'Price')),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          money(_range.start),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.accent,
                          ),
                        ),
                        Text(
                          money(_range.end),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.accent,
                          ),
                        ),
                      ],
                    ),
                    RangeSlider(
                      values: _range,
                      min: _lowest,
                      max: _highest,
                      activeColor: AppColors.accent,
                      inactiveColor: AppColors.line,
                      onChanged: (v) => setState(() => _range = v),
                    ),
                    if (_allStorages.isNotEmpty) ...[
                      _heading(trf('ទំហំផ្ទុក', 'Storage')),
                      _chips(_allStorages, _storages),
                    ],
                    if (_allRams.length > 1) ...[
                      _heading('RAM'),
                      _chips(_allRams, _rams),
                    ],
                    if (_hasBoth) ...[
                      _heading(trf('ស្ថានភាព', 'Condition')),
                      _choices<bool?>(
                        [
                          (null, trf('ទាំងអស់', 'All')),
                          (false, trf('ថ្មី', 'New')),
                          (true, trf('មួយទឹក', 'Used')),
                        ],
                        _used,
                        (u) => _used = u,
                      ),
                    ],
                    const SizedBox(height: AppSpacing.lg),
                  ],
                ),
              ),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, _result),
              child: Text(
                trf('បង្ហាញ $matches ទូរស័ព្ទ', 'Show $matches phones'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
