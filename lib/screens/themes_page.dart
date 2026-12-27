import 'package:material_ui/material_ui.dart';

import '../widgets/colombe_brand.dart';
import '../widgets/nuit.dart';

/// Choisir les couleurs et le fond de COLOMBE.
class ThemesPage extends StatefulWidget {
  const ThemesPage({super.key});

  @override
  State<ThemesPage> createState() => _ThemesPageState();
}

class _ThemesPageState extends State<ThemesPage> {
  NuitPalette _picked = NuitTheme.now;

  @override
  Widget build(BuildContext context) {
    final current = _picked.id == NuitTheme.now.id;
    return Stack(
      fit: StackFit.expand,
      children: [
        // Tout l'écran montre déjà le thème touché.
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 420),
          child: SizedBox.expand(
            key: ValueKey(_picked.id),
            child: CustomPaint(
              painter: NuitSky(palette: _picked, strength: 1.3),
            ),
          ),
        ),
        Scaffold(
          appBar: AppBar(title: const GlowTitle('Thèmes', size: 24)),
          body: LayoutBuilder(
            builder: (context, box) => GridView.builder(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 200,
                mainAxisExtent: 268,
                crossAxisSpacing: 14,
                mainAxisSpacing: 14,
              ),
              itemCount: NuitTheme.all.length,
              itemBuilder: (context, i) {
                final palette = NuitTheme.all[i];
                final on = palette.id == _picked.id;
                return Semantics(
                  button: true,
                  selected: on,
                  label: 'Thème ${palette.name}',
                  child: GestureDetector(
                    onTap: () => setState(() => _picked = palette),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(25),
                              gradient: on
                                  ? LinearGradient(
                                      begin: Alignment.topRight,
                                      end: Alignment.bottomLeft,
                                      colors: [
                                        palette.accent,
                                        palette.ring,
                                        palette.ring2,
                                      ],
                                    )
                                  : null,
                              color: on ? null : Nuit.trait,
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(22),
                              child: ThemePreview(palette),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          palette.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _picked.light
                                ? const Color(0xFF0C1236)
                                : Colors.white,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          palette.about,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: _picked.soft, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(26),
                  gradient: LinearGradient(
                    colors: [_picked.main, _picked.main2],
                  ),
                ),
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    disabledBackgroundColor: Colors.transparent,
                    foregroundColor: Colors.white,
                    disabledForegroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(52),
                  ),
                  onPressed: current ? null : () => NuitTheme.choose(_picked),
                  child: Text(
                    current ? 'C’est ton thème actuel' : 'Appliquer ce thème',
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Une petite discussion dessinée avec les couleurs d'un thème.
class ThemePreview extends StatelessWidget {
  const ThemePreview(this.palette, {super.key});
  final NuitPalette palette;

  @override
  Widget build(BuildContext context) {
    Widget bubble(double width, {bool mine = false}) => Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        width: width,
        height: 26,
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(13),
          color: mine ? null : palette.raised,
          gradient: mine
              ? LinearGradient(colors: [palette.main, palette.main2])
              : null,
        ),
        child: Container(
          height: 4,
          width: width * .55,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(2),
            color: mine ? const Color(0xCCFFFFFF) : palette.soft,
          ),
        ),
      ),
    );
    return CustomPaint(
      painter: NuitSky(palette: palette, strength: 1.8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
        child: Column(
          children: [
            Row(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: [palette.accent, palette.ring, palette.ring2],
                    ),
                  ),
                  child: CircleAvatar(backgroundColor: palette.panel),
                ),
                const SizedBox(width: 8),
                Container(
                  width: 54,
                  height: 5,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(3),
                    color: palette.light
                        ? const Color(0xE60C1236)
                        : const Color(0xE6FFFFFF),
                  ),
                ),
              ],
            ),
            const Spacer(),
            bubble(88),
            bubble(104, mine: true),
            bubble(66),
            const SizedBox(height: 6),
            Container(
              height: 34,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(17),
                color: palette.panel,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  Icon(
                    Icons.chat_bubble_rounded,
                    size: 14,
                    color: palette.accent,
                  ),
                  Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [palette.main, palette.main2],
                      ),
                    ),
                    child: const ColombeDove(size: 15),
                  ),
                  Icon(Icons.person_rounded, size: 14, color: palette.soft),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
