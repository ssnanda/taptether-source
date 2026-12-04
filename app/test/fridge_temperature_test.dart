import 'package:flutter_test/flutter_test.dart';
import 'package:taptether/fridge_temperature.dart';
import 'package:taptether/lg_thinq_features.dart';

void main() {
  test('fridge/freezer reported setpoints are kept separate by zone', () {
    final data = {
      'temperatureInUnits': [
        {'locationName': 'FRIDGE',
          'targetTemperatureF': 36, 'targetTemperatureC': 2},
        {'locationName': 'FREEZER',
          'targetTemperatureF': -2, 'targetTemperatureC': -19},
      ],
    };
    final readings = fridgeReadings(data);
    expect(readings, hasLength(2));
    expect(readings.first.identity, 'FREEZER:target');
    expect(readings.last.identity, 'FRIDGE:target');
    expect(readings.last.unit, 'F');
    expect(readings.last.text, '36°F');
  });

  test('measured temperatures and target setpoints never mix', () {
    final readings = fridgeReadings({
      'temperatureInUnits': [
        {'locationName': 'FRIDGE',
          'currentTemperatureF': 44, 'targetTemperatureF': 36},
        {'locationName': 'FREEZER',
          'temperatureF': -1, 'targetTemperatureF': -2},
      ],
    });
    expect(readings, hasLength(4));
    expect(readings.where((r) => r.kind == 'actual'), hasLength(2));
    expect(readings.where((r) => r.kind == 'target'), hasLength(2));
  });

  test('first sample is baseline and unchanged readings have no alert', () {
    final now = fridgeReadings({
      'temperatureInUnits': [
        {'locationName': 'FRIDGE', 'targetTemperatureF': 37},
      ],
    });
    expect(compareFridgeReadings({}, now), isEmpty);
    expect(compareFridgeReadings({
      now.single.identity: now.single,
    }, now), isEmpty);
  });

  test('changing a setpoint produces change, not measured-temp alert', () {
    final before = FridgeTemperatureReading(
        zone: 'FRIDGE', kind: 'target', value: 37, unit: 'F');
    final after = FridgeTemperatureReading(
        zone: 'FRIDGE', kind: 'target', value: 39, unit: 'F');
    final changed = compareFridgeReadings({
      before.identity: before,
    }, [after]);
    expect(changed.single.after.kind, 'target');
    expect(changed.single.before.text, '37°F');
    expect(changed.single.after.text, '39°F');
  });

  test('unit switch is baseline reset, not a temperature alarm', () {
    const fahrenheit = FridgeTemperatureReading(
        zone: 'FREEZER', kind: 'actual', value: 0, unit: 'F');
    const celsius = FridgeTemperatureReading(
        zone: 'FREEZER', kind: 'actual', value: -18, unit: 'C');
    expect(compareFridgeReadings({
      fahrenheit.identity: fahrenheit,
    }, [celsius]), isEmpty);
  });

  test('hold drift reports only held setpoints that moved, same unit', () {
    const held = FridgeTemperatureReading(
        zone: 'FRIDGE', kind: 'target', value: 33, unit: 'F');
    final current = fridgeReadings({
      'temperatureInUnits': [
        {'locationName': 'FRIDGE', 'targetTemperatureF': 43},
        {'locationName': 'FREEZER', 'targetTemperatureF': 0},
      ],
    });
    final drift = fridgeHoldDrift({held.identity: held}, current);
    expect(drift, hasLength(1));
    expect(drift.single.before.text, '33°F');
    expect(drift.single.after.text, '43°F');
    const celsius = FridgeTemperatureReading(
        zone: 'FRIDGE', kind: 'target', value: 1, unit: 'C');
    expect(fridgeHoldDrift({celsius.identity: celsius}, current), isEmpty);
    expect(fridgeHoldDrift({}, current), isEmpty);
  });

  test('restore command targets the fridge zone within the LG range', () {
    final profile = {
      'property': {
        'temperatureInUnits': [
          {
            'locationName': 'FRIDGE',
            'targetTemperatureF': {
              'type': 'range', 'mode': ['r', 'w'],
              'value': {'w': {'min': 33, 'max': 43, 'step': 1}},
            },
          },
        ],
      },
    };
    final state = {
      'temperatureInUnits': [
        {'locationName': 'FRIDGE', 'targetTemperatureF': 43},
      ],
    };
    final features = thinQFeatures(profile, state);
    const held = FridgeTemperatureReading(
        zone: 'FRIDGE', kind: 'target', value: 33, unit: 'F');
    final feature = fridgeSetpointFeature(features, held);
    expect(feature, isNotNull);
    expect(feature!.command(33), {
      'temperatureInUnits': {
        'targetTemperatureF': 33, 'locationName': 'FRIDGE',
      },
    });
    const outOfRange = FridgeTemperatureReading(
        zone: 'FRIDGE', kind: 'target', value: 20, unit: 'F');
    expect(fridgeSetpointFeature(features, outOfRange), isNull);
    const freezer = FridgeTemperatureReading(
        zone: 'FREEZER', kind: 'target', value: 0, unit: 'F');
    expect(fridgeSetpointFeature(features, freezer), isNull);
  });
}
