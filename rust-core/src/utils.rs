//! 平台无关的工具函数：RSA 加密、PPT→PDF、ICS 导出、回放鉴权签名、字幕保存。
//! 移植自 docs/upstream/src/utils/common.rs（去掉了对 model::Config 的依赖）。

use crate::error::{Result, ZlaError};
use crate::model::{SubtitleContent, SubtitleOptions};
use image::{ColorType, GenericImageView, ImageFormat};
use miniz_oxide::deflate::{compress_to_vec_zlib, CompressionLevel};
use num::BigUint;
use pdf_writer::{Content, Filter, Finish, Name, Pdf, Rect, Ref};
use serde_json::Value;
use std::path::Path;
use std::time::{SystemTime, UNIX_EPOCH};

/// 裸 RSA（无填充）加密登录密码。1:1 复刻原版。
/// 对**整个密码字节串**做一次 modpow，结果按字节格式化为小写十六进制串。
pub fn rsa_no_padding(src: &str, modulus: &str, exponent: &str) -> Result<String> {
    let m = BigUint::parse_bytes(modulus.as_bytes(), 16)
        .ok_or_else(|| ZlaError::unexpected("modulus 不是合法十六进制"))?;
    let e = BigUint::parse_bytes(exponent.as_bytes(), 16)
        .ok_or_else(|| ZlaError::unexpected("exponent 不是合法十六进制"))?;
    let input_nr = BigUint::from_bytes_be(src.as_bytes());
    let crypt_nr = input_nr.modpow(&e, &m);
    Ok(crypt_nr
        .to_bytes_be()
        .iter()
        .map(|byte| format!("{:02x}", byte))
        .collect())
}

/// 智云回放 `t=` 鉴权签名。1:1 复刻原版 get_auth_play_url。
pub fn get_auth_play_url(url: &str, id: &str, tenant_id: &str, phone: &str) -> Result<String> {
    let timestamp = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_err(|e| ZlaError::other(e.to_string()))?
        .as_secs();
    let reverse_phone = phone.chars().rev().collect::<String>();
    let resource_url = url::Url::parse(url)
        .map_err(|e| ZlaError::unexpected(format!("回放 URL 解析失败: {e}")))?
        .path()
        .to_string();
    let key = format!(
        "{}-{}-{:x}",
        id,
        timestamp,
        md5::compute(format!(
            "{}{}{}{}{}",
            resource_url, id, tenant_id, reverse_phone, timestamp
        ))
    );
    Ok(if url.contains('?') {
        format!("{}&t={}", url, key)
    } else {
        format!("{}?t={}", url, key)
    })
}

/// PPT 图片合成 PDF。移植自原版 images_to_pdf（pdf-writer）。
pub fn images_to_pdf(image_paths: &[String], pdf_path: &str) -> Result<()> {
    let mut pdf = Pdf::new();

    let mut page_ids = Vec::new();
    let mut image_ids = Vec::new();
    let mut s_mask_ids = Vec::new();
    let mut content_ids = Vec::new();

    let catalog_id = Ref::new(1);
    let page_tree_id = Ref::new(2);

    for (index, path) in image_paths.iter().enumerate() {
        page_ids.push(Ref::new((index + 1) as i32 * 4 + 1));
        image_ids.push(Ref::new((index + 1) as i32 * 4 + 2));
        s_mask_ids.push(Ref::new((index + 1) as i32 * 4 + 3));
        content_ids.push(Ref::new((index + 1) as i32 * 4 + 4));

        let image_path = Path::new(path);
        let data = std::fs::read(image_path)?;
        let format = image::guess_format(&data)
            .map_err(|e| ZlaError::unexpected(format!("无法识别图片格式: {e}")))?;
        let dynamic = image::load_from_memory(&data)
            .map_err(|e| ZlaError::unexpected(format!("图片解码失败: {e}")))?;

        let (filter, encoded, mask) = match format {
            ImageFormat::Jpeg => {
                if dynamic.color() != ColorType::Rgb8 {
                    return Err(ZlaError::unexpected("JPEG 期望 Rgb8"));
                }
                (Filter::DctDecode, data, None)
            }
            ImageFormat::Png => {
                let level = CompressionLevel::DefaultLevel as u8;
                let encoded = compress_to_vec_zlib(dynamic.to_rgb8().as_raw(), level);
                let mask = dynamic.color().has_alpha().then(|| {
                    let alphas: Vec<_> = dynamic.pixels().map(|p| (p.2).0[3]).collect();
                    compress_to_vec_zlib(&alphas, level)
                });
                (Filter::FlateDecode, encoded, mask)
            }
            _ => return Err(ZlaError::unexpected("不支持的图片格式（仅 JPEG/PNG）")),
        };

        let width = dynamic.width() as f32;
        let height = dynamic.height() as f32;
        let rect = Rect::new(0.0, 0.0, width, height);

        let mut page = pdf.page(page_ids[index]);
        page.media_box(rect);
        page.parent(page_tree_id);
        page.contents(content_ids[index]);
        let stem = image_path
            .file_stem()
            .and_then(|s| s.to_str())
            .unwrap_or("img");
        let image_name = Name(stem.as_bytes());
        page.resources().x_objects().pair(image_name, image_ids[index]);
        page.finish();

        let mut image = pdf.image_xobject(image_ids[index], &encoded);
        image.filter(filter);
        image.width(dynamic.width() as i32);
        image.height(dynamic.height() as i32);
        image.color_space().device_rgb();
        image.bits_per_component(8);
        if mask.is_some() {
            image.s_mask(s_mask_ids[index]);
        }
        image.finish();

        if let Some(encoded) = &mask {
            let mut s_mask = pdf.image_xobject(s_mask_ids[index], encoded);
            s_mask.filter(filter);
            s_mask.width(dynamic.width() as i32);
            s_mask.height(dynamic.height() as i32);
            s_mask.color_space().device_gray();
            s_mask.bits_per_component(8);
            s_mask.finish();
        }

        let w = dynamic.width() as f32;
        let h = dynamic.height() as f32;

        let mut content = Content::new();
        content.save_state();
        content.transform([w, 0.0, 0.0, h, 0.0, 0.0]);
        content.x_object(image_name);
        content.restore_state();
        pdf.stream(content_ids[index], &content.finish());
    }

    pdf.catalog(catalog_id).pages(page_tree_id);
    let page_num = page_ids.len() as i32;
    pdf.pages(page_tree_id).kids(page_ids).count(page_num);

    std::fs::write(pdf_path, pdf.finish())?;
    Ok(())
}

/// 导出待办为 .ics。移植自原版 export_todo_ics。
pub fn export_todo_ics(todo_list: &[Value], ics_path: &str) -> Result<()> {
    use std::io::Write;

    let todo_list: Vec<&Value> = todo_list
        .iter()
        .filter(|todo| !todo["end_time"].is_null())
        .collect();

    let mut ics_file = std::fs::File::create(ics_path)?;
    writeln!(ics_file, "BEGIN:VCALENDAR")?;
    writeln!(ics_file, "VERSION:2.0")?;
    writeln!(ics_file, "PRODID:-//Learning in ZJU//EN")?;

    for todo in todo_list {
        let end_time = todo["end_time"]
            .as_str()
            .unwrap_or("1970-01-01T00:00:00Z")
            .replace('-', "")
            .replace(':', "");
        let course_name = todo["course_name"].as_str().unwrap_or("");
        let title = todo["title"].as_str().unwrap_or("");
        let url = format!(
            "https://courses.zju.edu.cn/course/{}/learning-activity#/{}?view=scores",
            todo["course_id"].as_i64().unwrap_or(0),
            todo["id"].as_i64().unwrap_or(0)
        );

        writeln!(ics_file, "BEGIN:VEVENT")?;
        writeln!(ics_file, "DTSTART:{}", end_time)?;
        writeln!(ics_file, "DTEND:{}", end_time)?;
        writeln!(ics_file, "SUMMARY:{}", title)?;
        writeln!(ics_file, "DESCRIPTION:{}", course_name)?;
        writeln!(ics_file, "URL:{}", url)?;
        writeln!(ics_file, "BEGIN:VALARM")?;
        writeln!(ics_file, "TRIGGER:-PT1H")?;
        writeln!(ics_file, "ACTION:DISPLAY")?;
        writeln!(
            ics_file,
            "DESCRIPTION:距离 {} 的 {} 截止仅剩 1 小时",
            course_name, title
        )?;
        writeln!(ics_file, "END:VALARM")?;
        writeln!(ics_file, "END:VEVENT")?;
    }

    writeln!(ics_file, "END:VCALENDAR")?;
    Ok(())
}

pub fn format_srt_timestamp(seconds: u64) -> String {
    let hours = seconds / 3600;
    let minutes = (seconds % 3600) / 60;
    let secs = seconds % 60;
    format!("{:02}:{:02}:{:02},000", hours, minutes, secs)
}

/// 保存字幕。移植自原版 save_subtitle，把 Config 替换成 SubtitleOptions。
pub async fn save_subtitle(
    contents: &[SubtitleContent],
    base_path: &Path,
    file_stem: &str,
    opts: &SubtitleOptions,
) -> Result<()> {
    for lang in &opts.languages {
        let (suffix, is_mixed, is_en) = match lang.as_str() {
            "zh" => ("zh", false, false),
            "en" => ("en", false, true),
            "mixed" => ("zh-en", true, false),
            _ => continue,
        };
        let ext = match opts.format.as_str() {
            "md" => "md",
            "txt" => "txt",
            _ => "srt",
        };
        let file_name = format!("{}.{}.{}", file_stem, suffix, ext);
        let file_path = base_path.join(&file_name);

        let mut out = String::new();
        for (index, content) in contents.iter().enumerate() {
            let text_content = if is_mixed {
                let zh = &content.text;
                let en = &content.trans_text;
                if en.trim().is_empty() {
                    zh.clone()
                } else if zh.trim().is_empty() {
                    en.clone()
                } else {
                    format!("{}\n{}", zh, en)
                }
            } else if is_en {
                content.trans_text.clone()
            } else {
                content.text.clone()
            };

            if text_content.trim().is_empty() {
                continue;
            }

            match opts.format.as_str() {
                "md" => {
                    if opts.with_timestamps {
                        out.push_str(&format!(
                            "**[{}]**\n{}\n\n",
                            format_srt_timestamp(content.begin_sec),
                            text_content
                        ));
                    } else {
                        out.push_str(&text_content);
                        out.push_str("\n\n");
                    }
                }
                "txt" => {
                    if opts.with_timestamps {
                        out.push_str(&format!(
                            "[{}]\n{}\n\n",
                            format_srt_timestamp(content.begin_sec),
                            text_content
                        ));
                    } else {
                        out.push_str(&text_content);
                        out.push('\n');
                    }
                }
                _ => {
                    // srt
                    out.push_str(&format!("{}\n", index + 1));
                    out.push_str(&format!(
                        "{} --> {}\n",
                        format_srt_timestamp(content.begin_sec),
                        format_srt_timestamp(content.end_sec)
                    ));
                    out.push_str(&text_content);
                    out.push_str("\n\n");
                }
            }
        }

        if let Some(parent) = file_path.parent() {
            std::fs::create_dir_all(parent)?;
        }
        tokio::fs::write(&file_path, out).await?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rsa_no_padding_is_deterministic_and_hex() {
        // 用一对小的 modulus/exponent 自洽校验：输出应为合法小写十六进制串。
        let out = rsa_no_padding("hello", "b3a1f7", "10001").unwrap();
        assert!(out.chars().all(|c| c.is_ascii_hexdigit()));
        // 同样输入两次结果一致
        let out2 = rsa_no_padding("hello", "b3a1f7", "10001").unwrap();
        assert_eq!(out, out2);
    }

    #[test]
    fn srt_timestamp_format() {
        assert_eq!(format_srt_timestamp(0), "00:00:00,000");
        assert_eq!(format_srt_timestamp(3661), "01:01:01,000");
    }

    #[test]
    fn auth_play_url_appends_token() {
        let u = get_auth_play_url("https://a.b/c/d.m3u8", "1", "112", "13800138000").unwrap();
        assert!(u.starts_with("https://a.b/c/d.m3u8?t=1-"));
        let u2 = get_auth_play_url("https://a.b/c?x=1", "1", "112", "13800138000").unwrap();
        assert!(u2.contains("&t=1-"));
    }
}
