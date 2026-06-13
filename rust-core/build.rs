fn main() {
    // 仅交叉编译到 ohos 目标时执行 napi 构建步骤；宿主 cargo test 时跳过。
    let is_ohos = std::env::var("CARGO_CFG_TARGET_ENV").as_deref() == Ok("ohos");
    if is_ohos {
        // ⚠️ 若 ohrs 脚手架生成的 build.rs 与此不同，以 ohrs 的为准。
        napi_build_ohos::setup();
    }
}
