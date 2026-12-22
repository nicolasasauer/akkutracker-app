import 'package:flutter/material.dart';

import '../zustand/app_daten.dart';
import 'auswertung_seite.dart';
import 'einstellungen_seite.dart';
import 'gestaltung.dart';
import 'jetzt_seite.dart';
import 'ladungen_seite.dart';
import 'verlauf_seite.dart';

/// Vier Bereiche in einer unteren Navigation, die Einstellungen hinter dem
/// Zahnrad.
///
/// | Bereich    | Frage                                    |
/// |------------|------------------------------------------|
/// | Jetzt      | Was passiert gerade, welches Ladegeraet? |
/// | Verlauf    | Wie sah der Tag aus — auch ohne Laden?   |
/// | Auswertung | Welches Ladegeraet ist kuehler/schneller?|
/// | Ladungen   | Jede einzelne Ladung, umbuchbar          |
class HauptSeite extends StatefulWidget {
  final Darstellung darstellung;
  const HauptSeite({super.key, required this.darstellung});

  @override
  State<HauptSeite> createState() => _HauptSeiteState();
}

class _HauptSeiteState extends State<HauptSeite> with WidgetsBindingObserver {
  int _reiter = 0;
  AppScope? _scope;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = AppScope.von(context);
    if (_scope?.daten != scope.daten) {
      _scope = scope;
      // Nach einer Ladung gibt es neue Daten fuer die Auswertung.
      scope.live.aufLadungsende = () => scope.daten.aktualisieren();
      scope.live.starten();
      scope.daten.starten();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState zustand) {
    final scope = _scope;
    if (scope == null) return;
    if (zustand == AppLifecycleState.resumed) {
      // Waehrend die App weg war, kann der Dienst Punkte geschrieben haben.
      // Hat sich nichts geaendert, merkt AppDaten das am Fingerabdruck.
      scope.live.starten();
      scope.daten.aktualisieren();
    } else if (zustand == AppLifecycleState.paused) {
      // Im Hintergrund sieht niemand die Livewerte.
      scope.live.pausieren();
    }
  }

  @override
  Widget build(BuildContext context) {
    final zahnrad = IconButton(
      tooltip: 'Einstellungen',
      icon: const Icon(Icons.settings_outlined),
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => EinstellungenSeite(darstellung: widget.darstellung),
        ),
      ),
    );
    return Scaffold(
      body: IndexedStack(
        index: _reiter,
        children: [
          JetztSeite(aktionen: zahnrad),
          VerlaufSeite(aktionen: zahnrad),
          AuswertungSeite(aktionen: zahnrad),
          LadungenSeite(aktionen: zahnrad),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _reiter,
        onDestinationSelected: (i) => setState(() => _reiter = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.monitor_heart_outlined),
            selectedIcon: Icon(Icons.monitor_heart),
            label: 'Jetzt',
          ),
          NavigationDestination(
            icon: Icon(Icons.timeline_outlined),
            selectedIcon: Icon(Icons.timeline),
            label: 'Verlauf',
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            selectedIcon: Icon(Icons.insights),
            label: 'Auswertung',
          ),
          NavigationDestination(
            icon: Icon(Icons.list_alt_outlined),
            selectedIcon: Icon(Icons.list_alt),
            label: 'Ladungen',
          ),
        ],
      ),
    );
  }
}
