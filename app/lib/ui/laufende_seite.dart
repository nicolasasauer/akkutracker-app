/// Die gerade laufende Ladung in derselben Ansicht wie eine abgeschlossene.
library;

import 'package:flutter/material.dart';

import '../analyse/laufende_ladung.dart';
import '../model/messpunkt.dart';
import '../zustand/app_daten.dart';
import 'bausteine.dart';
import 'gestaltung.dart';
import 'session_seite.dart';

class LaufendeSeite extends StatefulWidget {
  final int ladungId;
  const LaufendeSeite({super.key, required this.ladungId});

  @override
  State<LaufendeSeite> createState() => _LaufendeSeiteState();
}

class _LaufendeSeiteState extends State<LaufendeSeite> {
  LiveDaten? _live;
  AppDaten? _daten;
  List<Messpunkt> _punkte = const [];
  int _stand = -1;
  bool _geladen = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = AppScope.von(context);
    if (_live != scope.live) {
      _live?.removeListener(_pruefen);
      _live = scope.live..addListener(_pruefen);
      _daten = scope.daten;
      _pruefen();
    }
  }

  @override
  void dispose() {
    _live?.removeListener(_pruefen);
    super.dispose();
  }

  /// Neu lesen, sobald der Dienst einen Punkt geschrieben hat.
  Future<void> _pruefen() async {
    final z = _live!.zustand;
    if (z.ladungId == widget.ladungId && z.aktuellePunkte == _stand) return;
    _stand = z.aktuellePunkte;
    final punkte = await _daten!.laufendePunkte(widget.ladungId);
    if (!mounted) return;
    setState(() {
      _punkte = punkte;
      _geladen = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final daten = AppScope.von(context).daten;
    final live = AppScope.von(context).live;
    final typ = live.zustand.ladungId == widget.ladungId
        ? live.aktuelleLadeart
        : (_punkte.isEmpty ? 0 : _punkte.first.typ);
    final ladung = laufendeLadung(_punkte, typ);
    if (ladung != null) {
      return SessionSeite(
        kennzahlen: ladung.kennzahlen,
        session: ladung.session,
        name: daten.name(typ),
        farbe: ladeartFarbe(typ, Theme.of(context).brightness),
        typisch: daten.ergebnis?.kurveVon(typ),
        titel: 'Laufende Ladung',
        hinweis:
            'Vorläufig — die Zahlen ändern sich mit jedem Messpunkt und sind '
            'erst nach dem Abstecken endgültig.',
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Laufende Ladung')),
      body: _geladen
          ? const LeerHinweis(
              symbol: Icons.hourglass_bottom,
              titel: 'Noch zu wenige Messpunkte',
              text:
                  'Ein Punkt entsteht alle 30 Sekunden — nach ein paar Minuten '
                  'steht hier eine Kurve.',
            )
          : const Center(child: CircularProgressIndicator()),
    );
  }
}
