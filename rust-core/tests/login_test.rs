//! 宿主平台集成测试：用真实学号跑通 登录 → 拉课程 → 拉课件清单。
//! 凭据从环境变量读取，未设置则跳过（不算失败），以免 CI / 无凭据时报错。
//!
//! 运行：
//!   ZLA_TEST_USER=学号 ZLA_TEST_PWD=密码 cargo test -- --nocapture
//!
//! 这是移植正确性的"宿主平台验收"：与目标平台无关，秒级迭代。

use zla_core::zju_assist::ZjuAssist;

fn creds() -> Option<(String, String)> {
    match (std::env::var("ZLA_TEST_USER"), std::env::var("ZLA_TEST_PWD")) {
        (Ok(u), Ok(p)) if !u.is_empty() && !p.is_empty() => Some((u, p)),
        _ => {
            eprintln!("[skip] 未设置 ZLA_TEST_USER / ZLA_TEST_PWD，跳过真机集成测试");
            None
        }
    }
}

#[tokio::test]
async fn login_and_list_courses() {
    let Some((user, pwd)) = creds() else { return };

    let mut zju = ZjuAssist::new();
    zju.login(&user, &pwd).await.expect("登录应成功");
    assert!(zju.is_login());
    assert_eq!(zju.get_username(), user);

    let courses = zju.get_courses().await.expect("拉课程应成功");
    eprintln!("课程数: {}", courses.len());
    assert!(!courses.is_empty(), "至少应有一门课程");

    // 取第一门课的课件清单（不下载，只验证 API 链路）
    if let Some(first) = courses.first() {
        if let Some(cid) = first["id"].as_i64() {
            let uploads = zju
                .get_activities_uploads(cid)
                .await
                .expect("拉课件应成功");
            eprintln!("课程 {cid} 课件数: {}", uploads.len());
        }
    }
}

#[tokio::test]
async fn wrong_password_fails() {
    let Some((user, _)) = creds() else { return };
    let mut zju = ZjuAssist::new();
    let res = zju.login(&user, "definitely-wrong-password-xxxx").await;
    assert!(res.is_err(), "错误密码应登录失败");
    assert!(!zju.is_login());
}
