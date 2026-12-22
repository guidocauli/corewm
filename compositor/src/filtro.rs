// Core:WM — ION — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//! Filtri colore con OpenGL ES: il monitor si disegna in una texture (con
//! le sole zone cambiate) e la texture va sullo schermo attraverso uno
//! shader che applica la matrice del filtro (accessibilita.rs). Con pixman
//! il filtro si applica in tty.rs, copiando l'ombra.

use smithay::{
    backend::{
        allocator::Fourcc,
        renderer::{
            damage::OutputDamageTracker,
            element::{
                texture::{TextureRenderBuffer, TextureRenderElement},
                Kind,
            },
            gles::{element::TextureShaderElement, GlesRenderer, GlesTexProgram, GlesTexture, Uniform, UniformName, UniformType, UniformValue},
            Bind, Offscreen,
        },
    },
    utils::{Physical, Rectangle, Size, Transform},
};

use crate::accessibilita::Filtro;
use crate::render::ElementoUscita;

const SHADER: &str = r#"
//_DEFINES
#if defined(EXTERNAL)
#extension GL_OES_EGL_image_external : require
#endif
precision highp float;
#if defined(EXTERNAL)
uniform samplerExternalOES tex;
#else
uniform sampler2D tex;
#endif
uniform float alpha;
varying vec2 v_coords;
#if defined(DEBUG_FLAGS)
uniform float tint;
#endif
uniform mat3 matrice;
uniform float inverti;

void main() {
    vec4 c = texture2D(tex, v_coords);
#if defined(NO_ALPHA)
    c = vec4(c.rgb, 1.0);
#endif
    vec3 rgb = c.rgb;
    if (inverti > 0.5) {
        rgb = vec3(c.a) - rgb;
    }
    rgb = clamp(matrice * rgb, 0.0, c.a);
    gl_FragColor = vec4(rgb, c.a) * alpha;
}
"#;

/// Lo stato del filtro per un monitor.
pub struct FiltroGl {
    programma: GlesTexProgram,
    buf: TextureRenderBuffer<GlesTexture>,
    danni: OutputDamageTracker,
    dim: Size<i32, Physical>,
    scala: f64,
    /// Al primo disegno (o dopo un cambio) la texture va ridisegnata tutta.
    pieno: bool,
}

impl FiltroGl {
    pub fn nuovo(r: &mut GlesRenderer, dim: Size<i32, Physical>, scala: f64) -> Result<FiltroGl, String> {
        let programma = r
            .compile_custom_texture_shader(
                SHADER,
                &[UniformName::new("matrice", UniformType::Matrix3x3), UniformName::new("inverti", UniformType::_1f)],
            )
            .map_err(|e| format!("shader del filtro: {e}"))?;
        let tex: GlesTexture = Offscreen::<GlesTexture>::create_buffer(r, Fourcc::Abgr8888, (dim.w, dim.h).into())
            .map_err(|e| format!("texture del filtro: {e}"))?;
        let buf = TextureRenderBuffer::from_texture(r, tex, 1, Transform::Normal, None);
        Ok(FiltroGl { programma, buf, danni: OutputDamageTracker::new(dim, scala, Transform::Normal), dim, scala, pieno: true })
    }

    /// Ancora buono per questo monitor?
    pub fn adatto(&self, dim: Size<i32, Physical>, scala: f64) -> bool {
        self.dim == dim && self.scala == scala
    }

    /// Ridisegna tutto al prossimo giro (filtro cambiato, monitor riacceso).
    pub fn rinnova(&mut self) {
        self.pieno = true;
    }

    /// Disegna gli elementi nella texture (solo dove sono cambiati) e
    /// restituisce l'elemento con lo shader da mettere sul monitor.
    pub fn disegna(
        &mut self,
        r: &mut GlesRenderer,
        el: &[ElementoUscita<GlesRenderer>],
        fondo: [f32; 4],
        filtro: Filtro,
        logico: Size<i32, smithay::utils::Logical>,
    ) -> Result<TextureShaderElement, String> {
        let eta = if std::mem::take(&mut self.pieno) { 0 } else { 1 };
        let danni = &mut self.danni;
        let mut ctx = self.buf.render();
        ctx.draw(|tex| -> Result<Vec<Rectangle<i32, smithay::utils::Buffer>>, String> {
            let mut fb = r.bind(tex).map_err(|e| format!("bind del filtro: {e}"))?;
            let esito = danni.render_output(r, &mut fb, eta, el, fondo).map_err(|e| format!("disegno del filtro: {e:?}"))?;
            Ok(esito
                .damage
                .map(|d| d.iter().map(|z| Rectangle::new((z.loc.x, z.loc.y).into(), (z.size.w, z.size.h).into())).collect())
                .unwrap_or_default())
        })?;
        drop(ctx);
        let (m, inverti) = filtro.matrice();
        let elemento = TextureRenderElement::from_texture_render_buffer((0.0, 0.0), &self.buf, None, None, Some(logico), Kind::Unspecified);
        Ok(TextureShaderElement::new(
            elemento,
            self.programma.clone(),
            vec![
                Uniform::new("matrice", UniformValue::Matrix3x3 { matrices: vec![m], transpose: true }),
                Uniform::new("inverti", UniformValue::_1f(if inverti { 1.0 } else { 0.0 })),
            ],
        ))
    }
}
