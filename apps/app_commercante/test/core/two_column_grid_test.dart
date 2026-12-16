import 'package:app_commercante/core/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('titre sur deux lignes et grand texte : les cartes grandissent sans déborder', (tester) async {
    tester.view.physicalSize = const Size(320 * 3, 640 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    Widget card(String label) => Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label), const Text('16,900 MRU', style: TextStyle(fontSize: 22))])));

    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
        child: Scaffold(body: ListView(children: [TwoColumnGrid(children: [card("Chiffre d'affaires · Aujourd'hui"), card('En rupture'), card('Commandes à traiter')])])),
      ),
    ));

    expect(tester.takeException(), isNull);
    final first = tester.getSize(find.byType(Card).at(0));
    expect(tester.getSize(find.byType(Card).at(1)).height, first.height, reason: 'même hauteur sur une rangée');
    expect(tester.getSize(find.byType(Card).at(2)).width, first.width, reason: 'une carte seule garde la largeur d\'une colonne');
  });
}
