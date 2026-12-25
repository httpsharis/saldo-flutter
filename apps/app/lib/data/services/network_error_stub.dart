/// Web/stub implementation where `dart:io` `SocketException` does not exist.
library;

bool isSocketException(Object error) => false;
