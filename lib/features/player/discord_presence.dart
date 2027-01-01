/// Titre en cours affiché sur le profil Discord (Windows).
///
/// Discord offre un tuyau local aux applications du PC : on y écrit le titre,
/// Discord l'affiche. Aucun compte ni mot de passe n'est demandé. Discord
/// fermé ou absent : rien ne se passe, la lecture n'en dépend jamais.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Identifiant **public** de l'application Discord « AnyMusic »
/// (discord.com/developers). Vide : l'affichage Discord n'existe pas.
const String kDiscordClientId = '1588370557018312818';

/// Discord n'offre ce tuyau qu'aux applications du PC.
bool get discordAvailable => Platform.isWindows && kDiscordClientId.isNotEmpty;

const String _prefKey = 'discord_presence';

typedef DiscordActivity = Map<String, Object?>;

/// Activité à afficher, ou `null` si rien ne joue.
DiscordActivity? discordActivityOf(PlayerState state, DateTime now) {
  final song = state.song;
  if (song == null || state.status != PlayerStatus.playing) return null;
  // Discord compte en temps réel : tout est ramené à la vitesse de lecture.
  final start = now.subtract(state.position * (1 / state.rate));
  final startMs = start.millisecondsSinceEpoch;
  final duration = state.duration;
  final cover = song.coverUrl, album = song.albumName;
  return {
    'type': 2, // « Écoute … »
    'status_display_type': 2, // … le titre, plutôt que le nom de l'app.
    'details': _text(song.title),
    if (song.artists.isNotEmpty) 'state': _text(song.artists.join(', ')),
    'timestamps': {
      'start': startMs,
      if (duration != null && duration > Duration.zero)
        'end': startMs + duration.inMilliseconds ~/ state.rate,
    },
    // Une pochette rangée sur le PC n'est pas visible par Discord.
    if (cover != null && cover.startsWith('https://') && cover.length <= 256)
      'assets': {
        'large_image': cover,
        if (album != null && album.isNotEmpty) 'large_text': _text(album),
      },
  };
}

/// Discord refuse moins de 2 ou plus de 128 caractères.
String _text(String value) {
  final runes = value.runes;
  return runes.length > 128
      ? '${String.fromCharCodes(runes.take(127))}…'
      : value.padRight(2);
}

/// Connexion au tuyau de Discord. Lève si Discord est absent ou refuse.
class DiscordRpc {
  RandomAccessFile? _pipe;

  /// Affiche [activity], ou efface l'affichage si `null`.
  Future<void> show(DiscordActivity? activity) async {
    if (_pipe == null) {
      if (activity == null) return;
      await _connect();
    }
    await _exchange(1, {
      'cmd': 'SET_ACTIVITY',
      'nonce': '${DateTime.now().microsecondsSinceEpoch}',
      'args': {'pid': pid, 'activity': activity},
    });
  }

  Future<void> _connect() async {
    for (var i = 0; ; i++) {
      try {
        // `\\?\` et non `\\.\` : Dart prendrait ce dernier pour un réseau.
        _pipe = await File('\\\\?\\pipe\\discord-ipc-$i')
            .open(mode: FileMode.write);
        break;
      } on FileSystemException {
        if (i == 9) rethrow;
      }
    }
    await _exchange(0, {'v': 1, 'client_id': kDiscordClientId});
  }

  /// Écrit puis lit la réponse : le tuyau ne sait pas faire les deux à la fois.
  Future<void> _exchange(int op, Map<String, Object?> body) async {
    try {
      await _write(op, utf8.encode(jsonEncode(body)));
      while (true) {
        final header = ByteData.sublistView(await _read(8));
        final answer = header.getUint32(0, Endian.little);
        final data = await _read(header.getUint32(4, Endian.little));
        if (answer == 1) return;
        if (answer != 3) throw FileSystemException(utf8.decode(data));
        await _write(4, data); // Discord vérifie que l'app est là.
      }
    } on FileSystemException {
      await close();
      rethrow;
    }
  }

  Future<void> _write(int op, List<int> data) async {
    final header = ByteData(8)
      ..setUint32(0, op, Endian.little)
      ..setUint32(4, data.length, Endian.little);
    await _pipe!.writeFrom([...header.buffer.asUint8List(), ...data]);
  }

  Future<Uint8List> _read(int length) async {
    final bytes = BytesBuilder();
    while (bytes.length < length) {
      final part = await _pipe!.read(length - bytes.length);
      if (part.isEmpty) throw const FileSystemException('Discord fermé');
      bytes.add(part);
    }
    return bytes.takeBytes();
  }

  Future<void> close() async {
    final pipe = _pipe;
    _pipe = null;
    try {
      await pipe?.close();
    } on FileSystemException {
      // Déjà fermé par Discord.
    }
  }
}

final discordRpcProvider = Provider<DiscordRpc>((ref) {
  final rpc = DiscordRpc();
  ref.onDispose(() => unawaited(rpc.close()));
  return rpc;
});

/// Réglage « Afficher sur Discord » ; suit le lecteur tant qu'il est écouté.
final discordPresenceProvider = NotifierProvider<DiscordPresence, bool>(
  DiscordPresence.new,
);

class DiscordPresence extends Notifier<bool> {
  /// Discord n'accepte que 5 changements par 20 s.
  static const Duration _pace = Duration(seconds: 4);

  /// Discord fermé : nouvel essai après ce délai.
  static const Duration _retry = Duration(seconds: 15);

  DiscordActivity? _wanted;
  DiscordActivity? _shown;
  Timer? _timer;
  bool _sending = false;
  DateTime _lastSent = DateTime(0);

  @override
  bool build() {
    ref.onDispose(() => _timer?.cancel());
    ref.listen(playerControllerProvider, (_, state) => _follow(state));
    unawaited(_load());
    return true;
  }

  Future<void> _load() async {
    final saved = (await SharedPreferences.getInstance()).getBool(_prefKey);
    if (!ref.mounted) return;
    if (saved != null) state = saved;
    _follow(ref.read(playerControllerProvider));
  }

  Future<void> setEnabled(bool value) async {
    state = value;
    _follow(ref.read(playerControllerProvider));
    await (await SharedPreferences.getInstance()).setBool(_prefKey, value);
  }

  void _follow(PlayerState player) {
    // Entre deux titres, l'ancien reste affiché : pas de clignotement.
    if (state && player.status == PlayerStatus.loading) return;
    final next = state ? discordActivityOf(player, DateTime.now()) : null;
    if (_same(_wanted, next)) return;
    _wanted = next;
    _plan(_pace - DateTime.now().difference(_lastSent));
  }

  void _plan(Duration delay) {
    if (_sending) return;
    _timer?.cancel();
    _timer = Timer(delay.isNegative ? Duration.zero : delay, _send);
  }

  Future<void> _send() async {
    final next = _wanted;
    if (_same(_shown, next)) return;
    _sending = true;
    var ok = true;
    try {
      await ref.read(discordRpcProvider).show(next);
      _shown = next;
    } on FileSystemException {
      ok = false;
      _shown = null;
    }
    _sending = false;
    if (!ref.mounted) return;
    _lastSent = DateTime.now();
    if (!_same(_shown, _wanted)) _plan(ok ? _pace : _retry);
  }

  /// Même affichage, à 2 s près : la position avance toute seule sur Discord,
  /// seul un saut dans le titre mérite un nouvel envoi.
  static bool _same(DiscordActivity? a, DiscordActivity? b) {
    if (a == null || b == null) return a == b;
    final ta = a['timestamps']! as Map, tb = b['timestamps']! as Map;
    String rest(DiscordActivity x) => jsonEncode({...x, 'timestamps': null});
    return rest(a) == rest(b) &&
        ta.length == tb.length &&
        ta.keys.every((k) => ((ta[k] as int) - (tb[k] as int)).abs() < 2000);
  }
}
