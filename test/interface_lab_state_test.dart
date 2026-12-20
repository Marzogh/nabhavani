import 'package:flutter_test/flutter_test.dart';
import 'package:nabhavani/interface_lab/lab_state.dart';

void main() {
  test('Browsing never changes the tuned station', () {
    final radio = LabState();
    addTearDown(radio.dispose);
    radio.select(labStations[3]);
    expect(radio.selected.id, '4bh');
    expect(radio.tuned.id, 'brisbane');
    expect(radio.playing, isTrue);
  });
  test('Tuning and playback controls have separate responsibilities', () {
    final radio = LabState();
    addTearDown(radio.dispose);
    radio.tune(labStations[3]);
    radio.select(labStations[1]);
    radio.togglePlayback();
    expect(radio.playing, isFalse);
    expect(radio.tuned.id, '4bh');
    expect(radio.selected.id, 'rn');
    radio.togglePlayback();
    expect(radio.playing, isTrue);
  });
  test('Searching does not interrupt playback', () {
    final radio = LabState();
    addTearDown(radio.dispose);
    radio.search('India');
    expect(radio.visibleStations.single.id, 'vividh');
    expect(radio.tuned.id, 'brisbane');
    expect(radio.playing, isTrue);
  });
  test('Volume is bounded', () {
    final radio = LabState();
    addTearDown(radio.dispose);
    radio.setVolume(2);
    expect(radio.volume, 1);
    radio.setVolume(-1);
    expect(radio.volume, 0);
  });
}
