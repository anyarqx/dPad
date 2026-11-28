import 'package:material_ui/material_ui.dart';
import 'package:forui/forui.dart';

import 'app_theme.dart';

class PageHeader extends StatelessWidget {
  final String title;
  final List<Widget> actions;
  final String? subtitle;
  final bool section;
  final Widget? titleContent, leading;
  const PageHeader({
    super.key,
    required this.title,
    this.actions = const [],
    this.subtitle,
    this.titleContent,
    this.leading,
    this.section = false,
  });
  @override
  Widget build(BuildContext c) => Material(
    color: section ? Colors.transparent : AppSurfaces.of(c).header,
    child: Padding(
      padding: EdgeInsets.symmetric(
        horizontal: section
            ? 0
            : MediaQuery.sizeOf(c).width < 600
            ? 16
            : 24,
        vertical: section ? 6 : 10,
      ),
      child: LayoutBuilder(
        builder: (c, constraints) {
          final text = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: section ? 16 : 20,
                  height: 1.25,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (subtitle?.trim().isNotEmpty == true)
                Tooltip(
                  message: subtitle!,
                  excludeFromSemantics: true,
                  child: Text(
                    subtitle!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      color: FTheme.of(c).colors.mutedForeground,
                    ),
                  ),
                ),
            ],
          );
          final heading =
              titleContent ??
              (leading == null
                  ? text
                  : Row(
                      children: [
                        leading!,
                        Expanded(child: text),
                      ],
                    ));
          if (actions.isEmpty) return heading;
          final toolbar = Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: actions,
          );
          final inline =
              constraints.maxWidth >= MediaQuery.textScalerOf(c).scale(690) ||
              (actions.length == 1 && actions.single is IconButton);
          return inline
              ? Row(
                  children: [
                    Expanded(child: heading),
                    const SizedBox(width: 12),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth:
                            constraints.maxWidth *
                            (titleContent == null ? .62 : .68),
                      ),
                      child: toolbar,
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [heading, const SizedBox(height: 4), toolbar],
                );
        },
      ),
    ),
  );
}

class PageLayout extends StatelessWidget {
  final Widget header;
  final List<Widget> children;
  const PageLayout({super.key, required this.header, required this.children});
  @override
  Widget build(BuildContext c) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      header,
      Expanded(
        child: Padding(
          padding: EdgeInsets.all(MediaQuery.sizeOf(c).width < 600 ? 12 : 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    ],
  );
}
