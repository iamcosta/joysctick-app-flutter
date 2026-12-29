import 'package:flutter_test/flutter_test.dart';
import 'package:joystick_app/main.dart';

void main() {
  testWidgets('JoystickApp renders connect overlay', (WidgetTester tester) async {
    await tester.pumpWidget(const JoystickApp());
    expect(find.text('Connect to Joystick Server'), findsOneWidget);
    expect(find.text('CONNECT'), findsOneWidget);
  });
}
