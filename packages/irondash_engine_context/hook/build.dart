import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_rust/native_toolchain_rust.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets ||
        input.config.code.targetOS != OS.android) {
      return;
    }

    await const RustBuilder(
      assetName: 'irondash_engine_context_native.dart',
      cratePath: 'android/rust',
      extraCargoEnvironmentVariables: {
        'RUSTFLAGS': '-C link-arg=-Wl,-z,max-page-size=16384 -C link-arg=-Wl,-z,common-page-size=16384',
      },
    ).run(input: input, output: output);
  });
}
