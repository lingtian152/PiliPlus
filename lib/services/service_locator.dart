import 'package:PiliPlus/services/audio_handler.dart';
import 'package:PiliPlus/services/audio_session.dart';

VideoPlayerServiceHandler? videoPlayerServiceHandler;
AudioSessionHandler? audioSessionHandler;

Future<void> setupServiceLocator() async {
  final audio = await initAudioService();
  videoPlayerServiceHandler = audio;
  audioSessionHandler = AudioSessionHandler();
}

/// Releases the app-level audio-session manager during a real engine shutdown.
/// The audio_service handler itself is process-managed and is not disposed here.
Future<void> disposeAudioSessionHandler() async {
  final handler = audioSessionHandler;
  audioSessionHandler = null;
  await handler?.dispose();
}
