/// IO platform implementation checking for `dart:io` `SocketException`.
library;

import 'dart:io';

bool isSocketException(Object error) => error is SocketException;
