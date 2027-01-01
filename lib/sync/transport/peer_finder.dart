/// Recherche des appareils AnyMusic ouverts sur le réseau local.
///
/// Chaque adresse du réseau est essayée une à une : contrairement à une
/// annonce diffusée, cela passe les répéteurs Wi-Fi qui la filtrent.
library;

import 'dart:io';

import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/sync/protocol/sync_protocol.dart';
import 'package:anymusic/sync/sync_types.dart';
import 'package:anymusic/sync/transport/sync_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef FoundPeer = ({String ip, DeviceInfo info});

/// Recherche utilisée par l'app ; remplacée dans les tests.
final peerFinderProvider =
    Provider<Future<List<FoundPeer>> Function(DeviceId self)>(
      (ref) =>
          (self) => findPeers(self: self),
    );

/// Adresses à essayer autour de [own].
/// shortcut: réseaux en /24 (box domestiques), lire le masque réel si un
/// réseau plus large se présente.
List<String> neighboursOf(Iterable<String> own) => [
  for (final prefix in {
    for (final ip in own)
      if (_isPrivate(ip)) ip.substring(0, ip.lastIndexOf('.') + 1),
  })
    for (var i = 1; i < 255; i++)
      if (!own.contains('$prefix$i')) '$prefix$i',
];

bool _isPrivate(String ip) =>
    ip.startsWith('192.168.') ||
    ip.startsWith('10.') ||
    RegExp(r'^172\.(1[6-9]|2\d|3[01])\.').hasMatch(ip);

/// Appareils qui répondent, sauf [self]. Ne lève jamais.
Future<List<FoundPeer>> findPeers({
  required DeviceId self,
  List<String>? hosts,
  int port = kDefaultSyncPort,
}) async {
  try {
    final targets =
        hosts ??
        neighboursOf([
          for (final interface in await NetworkInterface.list(
            type: InternetAddressType.IPv4,
          ))
            for (final address in interface.addresses) address.address,
        ]);
    final found = <FoundPeer>[];
    const batch = 128;
    for (var i = 0; i < targets.length; i += batch) {
      await Future.wait([
        for (final ip in targets.skip(i).take(batch))
          _ask(ip, port, self).then((peer) {
            if (peer != null) found.add(peer);
          }),
      ]);
    }
    return found;
  } on SocketException {
    return const [];
  }
}

Future<FoundPeer?> _ask(String ip, int port, DeviceId self) async {
  try {
    final socket = await Socket.connect(
      ip,
      port,
      timeout: const Duration(milliseconds: 1500),
    );
    socket.destroy();
  } on SocketException {
    return null;
  }
  final client = SyncClient(baseUrl: 'http://$ip:$port', deviceId: self);
  try {
    return switch (await client.getDeviceInfo()) {
      Ok(:final value) when value.deviceId != self => (ip: ip, info: value),
      _ => null,
    };
  } on TypeError {
    return null; // Autre programme sur ce port.
  } finally {
    client.close();
  }
}
