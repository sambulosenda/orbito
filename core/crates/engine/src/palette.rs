//! Automatic background colours from the video's own pixels: k-means on a small thumbnail,
//! then a gradient built from the most characterful cluster.

/// sRGB colour, 0..1.
pub type Rgb = [f32; 3];

/// Fallback when the frame has no usable colour (all white, black or grey).
pub const DEFAULT_TOP: Rgb = [0.36, 0.42, 0.98];
pub const DEFAULT_BOTTOM: Rgb = [0.09, 0.07, 0.25];

/// k-means (k = 6, 12 iterations, deterministic init) over RGBA8 pixels. Returns
/// (centre, share of pixels) sorted by share, largest first.
pub fn clusters(rgba: &[u8], k: usize) -> Vec<(Rgb, f32)> {
    let px: Vec<Rgb> = rgba
        .chunks_exact(4)
        .filter(|p| p[3] > 128)
        .map(|p| [p[0] as f32 / 255.0, p[1] as f32 / 255.0, p[2] as f32 / 255.0])
        .collect();
    if px.is_empty() {
        return Vec::new();
    }
    let k = k.min(px.len());
    // Deterministic farthest-point init, starting from the first pixel.
    let mut centres = vec![px[0]];
    while centres.len() < k {
        let far = px
            .iter()
            .max_by(|a, b| nearest(a, &centres).1.total_cmp(&nearest(b, &centres).1))
            .copied()
            .unwrap();
        centres.push(far);
    }
    let mut counts = vec![0usize; k];
    for _ in 0..12 {
        let mut sums = vec![[0.0f32; 3]; k];
        counts.iter_mut().for_each(|c| *c = 0);
        for p in &px {
            let (i, _) = nearest(p, &centres);
            counts[i] += 1;
            for c in 0..3 {
                sums[i][c] += p[c];
            }
        }
        for i in 0..k {
            if counts[i] > 0 {
                centres[i] = sums[i].map(|s| s / counts[i] as f32);
            }
        }
    }
    let mut out: Vec<(Rgb, f32)> =
        centres.into_iter().zip(counts).map(|(c, n)| (c, n as f32 / px.len() as f32)).collect();
    out.sort_by(|a, b| b.1.total_cmp(&a.1));
    out
}

fn nearest(p: &Rgb, centres: &[Rgb]) -> (usize, f32) {
    centres
        .iter()
        .enumerate()
        .map(|(i, c)| (i, (0..3).map(|j| (p[j] - c[j]).powi(2)).sum::<f32>()))
        .min_by(|a, b| a.1.total_cmp(&b.1))
        .unwrap()
}

fn rgb_to_hsl(c: Rgb) -> (f32, f32, f32) {
    let max = c[0].max(c[1]).max(c[2]);
    let min = c[0].min(c[1]).min(c[2]);
    let l = (max + min) / 2.0;
    if max - min < 1e-6 {
        return (0.0, 0.0, l);
    }
    let d = max - min;
    let s = if l > 0.5 { d / (2.0 - max - min) } else { d / (max + min) };
    let h = if max == c[0] {
        ((c[1] - c[2]) / d).rem_euclid(6.0)
    } else if max == c[1] {
        (c[2] - c[0]) / d + 2.0
    } else {
        (c[0] - c[1]) / d + 4.0
    };
    (h / 6.0, s, l)
}

fn hsl_to_rgb(h: f32, s: f32, l: f32) -> Rgb {
    let c = (1.0 - (2.0 * l - 1.0).abs()) * s;
    let hp = h * 6.0;
    let x = c * (1.0 - (hp.rem_euclid(2.0) - 1.0).abs());
    let (r, g, b) = match hp as i32 {
        0 => (c, x, 0.0),
        1 => (x, c, 0.0),
        2 => (0.0, c, x),
        3 => (0.0, x, c),
        4 => (x, 0.0, c),
        _ => (c, 0.0, x),
    };
    let m = l - c / 2.0;
    [r + m, g + m, b + m]
}

/// Picks a gradient (top, bottom) from a thumbnail of the video. Saturated accent colours win
/// over large neutral areas, because app screens are mostly white or black with a brand accent.
pub fn auto_gradient(rgba: &[u8]) -> (Rgb, Rgb) {
    let best = clusters(rgba, 6)
        .into_iter()
        .filter_map(|(c, share)| {
            let (h, s, l) = rgb_to_hsl(c);
            if s < 0.18 || !(0.12..=0.9).contains(&l) || share < 0.01 {
                return None;
            }
            Some(((h, s), s * s * share.sqrt()))
        })
        .max_by(|a, b| a.1.total_cmp(&b.1));
    match best {
        Some(((h, s), _)) => {
            let s = s.clamp(0.45, 0.85);
            // Slight hue shift between the stops makes the gradient feel less flat.
            (hsl_to_rgb(h, s, 0.62), hsl_to_rgb((h + 0.04).rem_euclid(1.0), s * 0.9, 0.16))
        }
        None => (DEFAULT_TOP, DEFAULT_BOTTOM),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn image(colours: &[([u8; 3], usize)]) -> Vec<u8> {
        colours.iter().flat_map(|(c, n)| std::iter::repeat([c[0], c[1], c[2], 255]).take(*n)).flatten().collect()
    }

    #[test]
    fn accent_beats_white_background() {
        // 90% white app screen with a green accent.
        let img = image(&[([250, 250, 250], 900), ([30, 200, 90], 100)]);
        let (top, _) = auto_gradient(&img);
        assert!(top[1] > top[0] && top[1] > top[2], "expected green, got {top:?}");
    }

    #[test]
    fn neutral_frame_falls_back_to_default() {
        let img = image(&[([255, 255, 255], 500), ([10, 10, 10], 500)]);
        assert_eq!(auto_gradient(&img), (DEFAULT_TOP, DEFAULT_BOTTOM));
    }

    #[test]
    fn hsl_round_trips() {
        let c = [0.2, 0.6, 0.9];
        let (h, s, l) = rgb_to_hsl(c);
        let back = hsl_to_rgb(h, s, l);
        for i in 0..3 {
            assert!((c[i] - back[i]).abs() < 1e-4);
        }
    }
}
