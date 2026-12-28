import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_rust/native_toolchain_rust.dart';

Future<void> main(List<String> args) => build(args, (input, output) async {
  if (!input.config.buildCodeAssets) return;
  final rustOnly = input.userDefines['rust_only'];
  if (rustOnly is! bool?) {
    throw const FormatException(
      'hooks.user_defines.jcore.rust_only must be a boolean',
    );
  }
  await RustBuilder(
    cratePath: '../rust/client',
    assetName: 'src/processing/native.dart',
    extraCargoBuildArgs: [
      '--locked',
      if (rustOnly == true) ...['--features', 'rust-only'],
    ],
  ).run(input: input, output: output);
});
