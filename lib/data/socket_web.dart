import 'dart:convert';
import 'package:web_socket_channel/web_socket_channel.dart';

WebSocketChannel openSocket(Uri uri, String token) => WebSocketChannel.connect(
  uri,
  protocols: [
    'aura.v1',
    if (token.isNotEmpty)
      'bearer.${base64Url.encode(utf8.encode(token)).replaceAll('=', '')}',
  ],
);
