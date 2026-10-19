import 'package:flutter_riverpod/flutter_riverpod.dart';

class BusinessRevision extends Notifier<int> {
  @override
  int build() => 0;
  void changed() => state++;
}

final businessRevisionProvider =
    NotifierProvider<BusinessRevision, int>(BusinessRevision.new);
