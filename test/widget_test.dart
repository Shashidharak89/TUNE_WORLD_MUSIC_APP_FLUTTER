import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tune_world/models/playlist_model.dart';
import 'package:tune_world/widgets/artwork_surface.dart';

void main() {
  testWidgets('player displays track content when artwork is missing', (tester) async {
    await tester.pumpWidget(const MaterialApp(home:ArtworkSurface(uri:null,child:Text('Now playing'))));
    expect(find.text('Now playing'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  test('playlist rows use the Firestore uploader name',(){
    final playlist=PlaylistModel.fromJson({'userId':'alice','userName':'Alice'});
    expect(playlist.userName,'Alice');
  });
}
