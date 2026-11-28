import 'package:material_ui/material_ui.dart';

class SectionTabs extends StatefulWidget {
  final List<String> items;
  final String value;
  final ValueChanged<String> onChanged;
  const SectionTabs({
    super.key,
    required this.items,
    required this.value,
    required this.onChanged,
  });
  @override
  State<SectionTabs> createState() => _SectionTabsState();
}

class _SectionTabsState extends State<SectionTabs>
    with TickerProviderStateMixin {
  late TabController controller;
  int get index =>
      widget.items.indexOf(widget.value).clamp(0, widget.items.length - 1);
  @override
  void initState() {
    super.initState();
    controller = TabController(
      length: widget.items.length,
      vsync: this,
      initialIndex: index,
    );
  }

  @override
  void didUpdateWidget(covariant SectionTabs old) {
    super.didUpdateWidget(old);
    if (old.items.length != widget.items.length) {
      controller.dispose();
      controller = TabController(
        length: widget.items.length,
        vsync: this,
        initialIndex: index,
      );
    } else if (controller.index != index) {
      controller.index = index;
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => TabBar(
    controller: controller,
    isScrollable: true,
    tabAlignment: TabAlignment.start,
    labelPadding: const EdgeInsets.symmetric(horizontal: 14),
    onTap: (i) => widget.onChanged(widget.items[i]),
    tabs: [
      for (final item in widget.items)
        Tab(height: 44, child: Text(item, maxLines: 1, softWrap: false)),
    ],
  );
}
