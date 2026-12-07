import 'package:firebase_core/firebase_core.dart';

/// Web Push VAPID public key from Firebase Console -> Cloud Messaging -> Web Push certificates.
const String kFirebaseWebVapidKey =
    'BPr8khG90EAvR-E6Zr80O4TINv1YEQ2XDOGV2ExF_MHOqtaOYse8TZShLH1purTC3hnkf7Vz_sNixDtzGuEo9XA';

/// Firebase Web App configuration for `chat-in-love`.
const FirebaseOptions firebaseWebOptions = FirebaseOptions(
  apiKey: 'AIzaSyA8MxwZVnnMQb3LYokz1RvipW_GR8jx06w',
  authDomain: 'chat-in-love.firebaseapp.com',
  projectId: 'chat-in-love',
  storageBucket: 'chat-in-love.firebasestorage.app',
  messagingSenderId: '17738791511',
  appId: '1:17738791511:web:8e33ebce6cb43183330112',
  measurementId: 'G-JQDMPHS50J',
);
