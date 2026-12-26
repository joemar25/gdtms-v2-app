import 'package:flutter_test/flutter_test.dart';
import 'package:fsi_courier_app/core/constants.dart';

void main() {
  test('catalog keeps existing codes and adds Inserted - Gate last', () {
    expect(kPlacementOptions.map((option) => option['value']).toList(), [
      'RECEIVED',
      'MAILBOX',
      'INSERTED_DOOR',
      'INSERTED_WINDOW',
      'INSERTED_GATE',
    ]);
    expect(kPlacementOptions.last, {
      'value': 'INSERTED_GATE',
      'label': 'Inserted - Gate',
    });
  });

  test('null allow-list shows gate and hides mailbox only for express', () {
    final express = visiblePlacementOptions(
      allowedPlacementTypes: null,
      isExpress: true,
    ).map((option) => option['value']);
    expect(express, isNot(contains('MAILBOX')));
    expect(
      express,
      containsAll([
        'RECEIVED',
        'INSERTED_DOOR',
        'INSERTED_WINDOW',
        'INSERTED_GATE',
      ]),
    );

    final traditional = visiblePlacementOptions(
      allowedPlacementTypes: null,
      isExpress: false,
    ).map((option) => option['value']);
    expect(
      traditional,
      containsAll([
        'RECEIVED',
        'MAILBOX',
        'INSERTED_DOOR',
        'INSERTED_WINDOW',
        'INSERTED_GATE',
      ]),
    );
  });

  test('a Received-only account hides Inserted - Gate', () {
    final values = visiblePlacementOptions(
      allowedPlacementTypes: ['RECEIVED'],
      isExpress: true,
    ).map((option) => option['value']);

    expect(values, ['RECEIVED']);
  });

  test('an allow-list can offer gate without offering mailbox', () {
    final values = visiblePlacementOptions(
      allowedPlacementTypes: ['RECEIVED', 'INSERTED_GATE'],
      isExpress: false,
    ).map((option) => option['value']).toList();

    expect(values, ['RECEIVED', 'INSERTED_GATE']);
  });

  test('an empty allow-list shows nothing', () {
    expect(
      visiblePlacementOptions(allowedPlacementTypes: [], isExpress: false),
      isEmpty,
    );
  });

  test('allow-list matching stays case-sensitive', () {
    final values = visiblePlacementOptions(
      allowedPlacementTypes: ['inserted_gate'],
      isExpress: false,
    );

    expect(values, isEmpty);
  });
}
