/// Image d'une pochette : copie locale d'un morceau téléchargé, sinon réseau.
library;

import 'dart:io';

import 'package:anymusic/data/covers/offline_covers.dart';
import 'package:flutter/widgets.dart';

/// Source de la pochette [url], décodée à [cacheWidth] pixels de large.
ImageProvider coverImage(String url, {int? cacheWidth}) {
  final path = OfflineCovers.current?.pathOf(url);
  final ImageProvider source = path == null
      ? NetworkImage(url)
      : FileImage(File(path));
  return ResizeImage.resizeIfNeeded(cacheWidth, null, source);
}
