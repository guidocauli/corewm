// corewm-ion (ION) — Guido Cauli <guido.cauli@gmail.com>
//
// Cosa si disegna su un'uscita, dall'alto in basso: cursore (solo da TTY),
// livelli superiori, finestre con le loro barre e bordi, livelli inferiori.

use std::sync::Mutex;

use smithay::{
    backend::{
        allocator::Fourcc,
        renderer::{
            element::{
                memory::{MemoryRenderBuffer, MemoryRenderBufferRenderElement},
                solid::SolidColorRenderElement,
                surface::{render_elements_from_surface_tree, WaylandSurfaceRenderElement},
                AsRenderElements, Kind,
            },
            ImportAll, ImportMem, Renderer,
        },
    },
    desktop::{layer_map_for_output, Window},
    input::pointer::{CursorImageAttributes, CursorImageStatus},
    output::Output,
    utils::{Point, Scale, Transform},
    wayland::{compositor::with_states, shell::wlr_layer::Layer},
};

use crate::{
    decor::{self, Aspetto, BARRA},
    layout::Rett,
    state::CoreWm,
    tema::Tema,
};

smithay::backend::renderer::element::render_elements! {
    pub Elemento<R> where R: ImportAll + ImportMem;
    Superficie=WaylandSurfaceRenderElement<R>,
    Memoria=MemoryRenderBufferRenderElement<R>,
    Ritaglio=smithay::backend::renderer::element::utils::CropRenderElement<WaylandSurfaceRenderElement<R>>,
    RitaglioMemoria=smithay::backend::renderer::element::utils::CropRenderElement<MemoryRenderBufferRenderElement<R>>,
    RitaglioTinta=smithay::backend::renderer::element::utils::CropRenderElement<SolidColorRenderElement>,
    Tinta=SolidColorRenderElement,
    Fetta=Fetta<WaylandSurfaceRenderElement<R>>,
    // menu e popup delle app: un tipo a sé per riconoscerli e portarli sopra
    // ai bordi e alle altre finestre (vedi alza_popup)
    Popup=smithay::backend::renderer::element::utils::RelocateRenderElement<WaylandSurfaceRenderElement<R>>,
    Miniatura=smithay::backend::renderer::element::utils::CropRenderElement<
        smithay::backend::renderer::element::utils::RelocateRenderElement<
            smithay::backend::renderer::element::utils::RescaleRenderElement<WaylandSurfaceRenderElement<R>>,
        >,
    >,
}

smithay::backend::renderer::element::render_elements! {
    /// Quello che va sul monitor: gli elementi così come sono, o ingranditi
    /// dalla lente attorno al puntatore (accessibilita.rs).
    pub ElementoUscita<R> where R: ImportAll + ImportMem;
    Base=Elemento<R>,
    Lente=smithay::backend::renderer::element::utils::RescaleRenderElement<Elemento<R>>,
}

/// Gli elementi di un monitor, con l'avviso visivo e la lente.
pub fn elementi<R: Renderer + ImportAll + ImportMem>(r: &mut R, st: &mut CoreWm, o: &Output, con_cursore: bool) -> Vec<ElementoUscita<R>>
where
    R::TextureId: Clone + Send + 'static,
{
    let mut v = elementi_base(r, st, o, con_cursore);
    let scala = Scale::from(o.current_scale().fractional_scale());
    // avviso visivo: un velo chiaro che svanisce, sopra tutto
    if let Some(a) = st.lampo.and_then(|da| crate::accessibilita::opacita_lampo(da, std::time::Instant::now())) {
        let geo = st.space.output_geometry(o).unwrap_or_default();
        st.velo_lampo.update((geo.size.w.max(1), geo.size.h.max(1)), [a, a, a, a]);
        v.insert(0, Elemento::Tinta(SolidColorRenderElement::from_buffer(&st.velo_lampo, (0, 0), scala, 1.0, Kind::Unspecified)));
    }
    // lente: solo sul monitor con il puntatore, attorno al puntatore
    let z = st.zoom;
    let punto = if z > 1.0 {
        st.seat.get_pointer().and_then(|p| {
            let geo = st.space.output_geometry(o)?;
            let pos = p.current_location();
            geo.to_f64().contains(pos).then(|| (pos - geo.loc.to_f64()).to_physical(scala).to_i32_round())
        })
    } else {
        None
    };
    match punto {
        Some(origine) => v
            .into_iter()
            .map(|e| ElementoUscita::Lente(smithay::backend::renderer::element::utils::RescaleRenderElement::from_element(e, origine, z)))
            .collect(),
        None => v.into_iter().map(ElementoUscita::Base).collect(),
    }
}

/// Una striscia ritagliata di una superficie, con un Id suo: le finestre con
/// gli angoli tagliati si disegnano a strisce, e ogni striscia deve avere un
/// Id stabile e diverso dalle altre per il calcolo delle zone da ridisegnare.
pub struct Fetta<E> {
    el: smithay::backend::renderer::element::utils::CropRenderElement<E>,
    id: smithay::backend::renderer::element::Id,
}

impl<E: smithay::backend::renderer::element::Element> smithay::backend::renderer::element::Element for Fetta<E> {
    fn id(&self) -> &smithay::backend::renderer::element::Id {
        &self.id
    }
    fn current_commit(&self) -> smithay::backend::renderer::utils::CommitCounter {
        self.el.current_commit()
    }
    fn src(&self) -> smithay::utils::Rectangle<f64, smithay::utils::Buffer> {
        self.el.src()
    }
    fn geometry(&self, scala: Scale<f64>) -> smithay::utils::Rectangle<i32, smithay::utils::Physical> {
        self.el.geometry(scala)
    }
    fn transform(&self) -> Transform {
        self.el.transform()
    }
    fn damage_since(
        &self,
        scala: Scale<f64>,
        commit: Option<smithay::backend::renderer::utils::CommitCounter>,
    ) -> smithay::backend::renderer::utils::DamageSet<i32, smithay::utils::Physical> {
        self.el.damage_since(scala, commit)
    }
    fn opaque_regions(&self, scala: Scale<f64>) -> smithay::backend::renderer::utils::OpaqueRegions<i32, smithay::utils::Physical> {
        self.el.opaque_regions(scala)
    }
    fn alpha(&self) -> f32 {
        self.el.alpha()
    }
    fn kind(&self) -> Kind {
        self.el.kind()
    }
}

impl<R: Renderer, E: smithay::backend::renderer::element::RenderElement<R>> smithay::backend::renderer::element::RenderElement<R> for Fetta<E> {
    fn draw(
        &self,
        frame: &mut R::Frame<'_, '_>,
        src: smithay::utils::Rectangle<f64, smithay::utils::Buffer>,
        dst: smithay::utils::Rectangle<i32, smithay::utils::Physical>,
        damage: &[smithay::utils::Rectangle<i32, smithay::utils::Physical>],
        opaque_regions: &[smithay::utils::Rectangle<i32, smithay::utils::Physical>],
    ) -> Result<(), R::Error> {
        self.el.draw(frame, src, dst, damage, opaque_regions)
    }
}

fn livelli<R: Renderer + ImportAll + ImportMem>(r: &mut R, o: &Output, strato: Layer, scala: Scale<f64>, v: &mut Vec<Elemento<R>>)
where
    R::TextureId: Clone + Send + 'static,
{
    let mappa = layer_map_for_output(o);
    for l in mappa.layers_on(strato).rev() {
        let Some(g) = mappa.layer_geometry(l) else { continue };
        let el: Vec<WaylandSurfaceRenderElement<R>> =
            l.render_elements(r, g.loc.to_physical_precise_round(scala), scala, 1.0);
        v.extend(el.into_iter().map(Elemento::Superficie));
    }
}

/// Elementi da disegnare, dal più in alto al più in basso.
fn elementi_base<R: Renderer + ImportAll + ImportMem>(r: &mut R, st: &mut CoreWm, o: &Output, con_cursore: bool) -> Vec<Elemento<R>>
where
    R::TextureId: Clone + Send + 'static,
{
    let mut v = Vec::new();
    // uno specchio disegna la sua sorgente, alla propria scala
    let scala = Scale::from(o.current_scale().fractional_scale());
    let a_riposo = st.a_riposo(o);
    let sorgente = st.sorgente_specchio(o);
    let o = sorgente.as_ref().unwrap_or(o);
    let geo_o = st.space.output_geometry(o).unwrap_or_default();

    // monitor a riposo (annidato: su DRM il CRTC è spento) e attenuazione
    // per inattività: un velo nero sopra tutto, cursore compreso
    let opacita = if a_riposo {
        Some(1.0)
    } else {
        st.alimentazione.attenuato_da.map(|da| crate::alimentazione::opacita_velo(da, std::time::Instant::now()))
    };
    if let Some(a) = opacita {
        st.velo_attenua.update((geo_o.size.w.max(1), geo_o.size.h.max(1)), [0.0, 0.0, 0.0, a]);
        v.push(Elemento::Tinta(SolidColorRenderElement::from_buffer(&st.velo_attenua, (0, 0), scala, 1.0, Kind::Unspecified)));
        if a_riposo {
            return v;
        }
    }

    // dissolvenza d'avvio e d'uscita: sopra tutto, cursore compreso
    if let Some(a) = st.opacita_dissolvenza() {
        st.velo_dissolvenza.update((geo_o.size.w.max(1), geo_o.size.h.max(1)), [0.0, 0.0, 0.0, a]);
        v.push(Elemento::Tinta(SolidColorRenderElement::from_buffer(&st.velo_dissolvenza, (0, 0), scala, 1.0, Kind::Unspecified)));
        if a >= 1.0 {
            return v;
        }
    }

    if con_cursore {
        cursore(r, st, o, scala, &mut v);
    }
    // l'elemento dei trascinamenti si disegna anche quando il cursore è
    // dell'host (ION annidato) o su un piano hardware
    if let Some(p) = st.seat.get_pointer() {
        let pos = p.current_location();
        if geo_o.to_f64().contains(pos) {
            sotto_il_mouse(r, st, pos - geo_o.loc.to_f64(), scala, &mut v);
        }
    }
    // suggerimento del pulsante della barra sotto il puntatore
    if st.blocco.is_none() {
        fumetto_pulsante(r, st, geo_o, scala, &mut v);
    }

    // sessione bloccata: solo la superficie di sblocco di questo monitor
    if let Some(b) = &st.blocco {
        for (n, l) in b {
            if *n == o.name() && l.alive() {
                let el: Vec<WaylandSurfaceRenderElement<R>> =
                    render_elements_from_surface_tree(r, l.wl_surface(), (0, 0), scala, 1.0, Kind::Unspecified);
                v.extend(el.into_iter().map(Elemento::Superficie));
            }
        }
        return v;
    }

    // i livelli Overlay (anello, impostazioni, linguette) stanno sopra tutto,
    // tranne il nido degli spazi, che va sopra anche a loro
    let inizio_overlay = v.len();
    livelli(r, o, Layer::Overlay, scala, &mut v);

    let c = Contesto {
        fessura: st.fessura(),
        geo_o,
        schermo: smithay::utils::Rectangle::<i32, smithay::utils::Logical>::from_size(geo_o.size).to_physical_precise_round(scala),
        scala,
        attiva: st.attiva(),
        bersaglio: st.bersaglio.clone(),
        sorgente: st.trascina.as_ref().filter(|t| t.mosso).map(|t| t.window.clone()),
        tema: st.tema.clone(),
        carattere: st.carattere.clone(),
        catturate: st.catturate(),
    };
    // nido degli spazi (tasto centrale, Super+Shift+Tab): sopra tutto
    if st.nido.as_ref().map(|n| n.uscita == o.name()).unwrap_or(false) {
        let overlay = v.split_off(inizio_overlay);
        nido(r, st, o, &c, &mut v);
        v.extend(overlay);
        livelli(r, o, Layer::Top, scala, &mut v);
        livelli(r, o, Layer::Bottom, scala, &mut v);
        livelli(r, o, Layer::Background, scala, &mut v);
        return v;
    }
    // vista delle finestre (Super+Tab): al posto delle finestre, le miniature
    // in chiusura: finita l'animazione si torna alle finestre
    if st.esposizione_uscente.as_ref().map(|e| e.avanzamento(st.anim_ms) <= 0.0).unwrap_or(false) {
        st.esposizione_uscente = None;
    }
    let qui = |e: &Option<crate::esposizione::Esposizione>| e.as_ref().map(|e| e.uscita == o.name()).unwrap_or(false);
    if qui(&st.esposizione) || (st.esposizione.is_none() && qui(&st.esposizione_uscente)) {
        esposizione(r, st, o, &c, &mut v);
        livelli(r, o, Layer::Top, scala, &mut v);
        livelli(r, o, Layer::Bottom, scala, &mut v);
        livelli(r, o, Layer::Background, scala, &mut v);
        return v;
    }

    let ordine: Vec<Window> = st.space.elements().rev().cloned().collect();
    use crate::state::PianoAlto;
    // schermo intero e suoi dialoghi: sopra la barra della shell
    let intere: Vec<Window> = ordine
        .iter()
        .filter(|w| w.z_index_sopra_intero() && st.space.outputs_for_element(w).contains(o))
        .cloned()
        .collect();
    let altre: Vec<Window> = ordine.iter().filter(|w| !w.z_index_sopra_intero()).cloned().collect();

    // una finestra a schermo intero copre anche la barra della shell
    let inizio = v.len();
    for w in &intere {
        disegna_finestra(r, st, w, &c, &mut v);
    }
    alza_popup(&mut v, inizio);
    livelli(r, o, Layer::Top, scala, &mut v);
    // trascinando una tessera: dove andrà
    if let Some(z) = st.rett_aggancio() {
        st.velo_aggancio.update((z.w.max(1), z.h.max(1)), c.tema.accento.f32());
        let pos = Point::<i32, smithay::utils::Logical>::from((z.x - geo_o.loc.x, z.y - geo_o.loc.y)).to_physical_precise_round(scala);
        let e = SolidColorRenderElement::from_buffer(&st.velo_aggancio, pos, scala, 0.25, Kind::Unspecified);
        if let Some(e) = smithay::backend::renderer::element::utils::CropRenderElement::from_element(e, scala, c.schermo) {
            v.push(Elemento::RitaglioTinta(e));
        }
    }
    // finestre chiuse che svaniscono: sopra le finestre, sotto la barra
    fantasmi(r, st, &c, &mut v);
    // i nodi stanno sopra le tessere e sotto le fluttuanti
    let inizio = v.len();
    let mut nodi_messi = false;
    for w in &altre {
        let tessera = st.indice(w).map(|i| !st.finestre[i].fluttuante).unwrap_or(false);
        // una tessera sta nella riga del suo monitor: una colonna a metà sul
        // bordo (scorrimento) non sborda nel monitor accanto
        let altrove = st
            .indice(w)
            .map(|i| {
                let f = &st.finestre[i];
                // una finestra che esce con la sua riga si vede solo sul suo monitor
                let fuori_riga = f.scivola.as_ref().map(|x| x.2 != o.name()).unwrap_or(false);
                fuori_riga || (!f.fluttuante && !f.schermo_intero && st.uscita_di_spazio(f.spazio).map(|u| &u != o).unwrap_or(false))
            })
            .unwrap_or(false);
        if altrove {
            continue;
        }
        if tessera && !nodi_messi {
            nodi(r, st, o, &c, &mut v);
            nodi_messi = true;
        }
        disegna_finestra(r, st, w, &c, &mut v);
    }
    alza_popup(&mut v, inizio);

    livelli(r, o, Layer::Bottom, scala, &mut v);
    livelli(r, o, Layer::Background, scala, &mut v);
    v
}

/// Le finestre chiuse dopo la richiesta: la loro istantanea (contenuto e
/// barra) svanisce scendendo un poco, come faceva la finestra viva.
fn fantasmi<R: Renderer + ImportAll + ImportMem>(r: &mut R, st: &CoreWm, c: &Contesto, v: &mut Vec<Elemento<R>>)
where
    R::TextureId: Clone + Send + 'static,
{
    if st.fantasmi.is_empty() {
        return;
    }
    let geo_o = c.geo_o;
    let scala = c.scala;
    let fis = |x: i32, y: i32| {
        Point::<f64, smithay::utils::Logical>::from(((x - geo_o.loc.x) as f64, (y - geo_o.loc.y) as f64)).to_physical(scala)
    };
    let metti = |r: &mut R, v: &mut Vec<Elemento<R>>, buf: &MemoryRenderBuffer, px: (i32, i32), x: i32, y: i32, w: i32, h: i32, alfa: f32| {
        if let Ok(e) = MemoryRenderBufferRenderElement::from_buffer(
            r,
            fis(x, y),
            buf,
            Some(alfa),
            Some(smithay::utils::Rectangle::from_size((px.0 as f64, px.1 as f64).into())),
            Some((w.max(1), h.max(1)).into()),
            Kind::Unspecified,
        ) {
            if let Some(e) = smithay::backend::renderer::element::utils::CropRenderElement::from_element(e, scala, c.schermo) {
                v.push(Elemento::RitaglioMemoria(e));
            }
        }
    };
    for f in &st.fantasmi {
        let t = f.tessera;
        let qui = t.x < geo_o.loc.x + geo_o.size.w && t.x + t.w > geo_o.loc.x && t.y < geo_o.loc.y + geo_o.size.h && t.y + t.h > geo_o.loc.y;
        if !qui || !st.visibile(f.spazio) {
            continue;
        }
        let p = st.avanzamento_fantasma(f);
        let alfa = (1.0 - p) as f32;
        let dy = (p * 12.0).round() as i32;
        if let Some((buf, px)) = &f.barra {
            metti(r, v, buf, *px, t.x, t.y + dy, t.w, crate::decor::BARRA, alfa);
        }
        let d = f.dove;
        metti(r, v, &f.contenuto.buf, f.contenuto.px, d.x, d.y + dy, d.w, d.h, alfa);
    }
}

/// I menu e i popup delle finestre disegnate da `inizio` in poi vanno sopra a
/// tutte quelle finestre: un menu contestuale che esce dalla finestra non
/// resta sotto al suo contorno, alla sua barra o alla finestra accanto.
/// L'ordine tra i popup (e tra il resto) non cambia.
fn alza_popup<R: Renderer + ImportAll + ImportMem>(v: &mut Vec<Elemento<R>>, inizio: usize)
where
    R::TextureId: Clone + Send + 'static,
{
    if inizio >= v.len() || !v[inizio..].iter().any(|e| matches!(e, Elemento::Popup(_))) {
        return;
    }
    let coda = v.split_off(inizio);
    let (popup, resto): (Vec<_>, Vec<_>) = coda.into_iter().partition(|e| matches!(e, Elemento::Popup(_)));
    v.extend(popup);
    v.extend(resto);
}

/// Nodi esagonali alle giunzioni tra le tessere del monitor. Niente nodi se
/// una finestra massimizzata o a schermo intero copre lo spazio.
fn nodi<R: Renderer + ImportAll + ImportMem>(r: &mut R, st: &mut CoreWm, o: &Output, c: &Contesto, v: &mut Vec<Elemento<R>>)
where
    R::TextureId: Clone + Send + 'static,
{
    let Some(n) = st.spazi_attivi.get(&o.name()).copied() else { return };
    let sullo_spazio: Vec<usize> = (0..st.finestre.len())
        .filter(|&i| st.finestre[i].spazio == n && st.finestre[i].verificata && !st.finestre[i].fuori_vista && !st.finestre[i].minimizzata)
        .collect();
    if sullo_spazio.iter().any(|&i| st.finestre[i].massimizzata || st.finestre[i].schermo_intero) {
        return;
    }
    let tessere: Vec<(Rett, bool)> = sullo_spazio
        .iter()
        .filter(|&&i| !st.finestre[i].fluttuante)
        .map(|&i| (st.finestre[i].tessera, c.attiva.as_ref() == Some(&st.finestre[i].window)))
        .collect();
    let rett: Vec<Rett> = tessere.iter().map(|t| t.0).collect();
    let punti = crate::layout::giunzioni(&rett, c.fessura);
    if punti.is_empty() {
        return;
    }
    let lato = (c.fessura + 8).clamp(10, 28);
    for (k, (x, y)) in punti.into_iter().enumerate() {
        // acceso se tocca la tessera attiva
        let vicino = c.fessura.max(1);
        let accesa = tessere.iter().any(|(t, a)| {
            *a && x >= t.x - vicino && x <= t.x + t.w + vicino && y >= t.y - vicino && y <= t.y + t.h + vicino
        });
        // un buffer per nodo: lo stesso buffer in due punti avrebbe lo stesso Id
        // e confonderebbe il calcolo delle zone da ridisegnare
        let chiave = (k, lato, accesa, c.tema.accento, c.tema.fondo);
        let buf = st.nodi.entry(chiave).or_insert_with(|| {
            let pixel = crate::decor::nodo(lato, c.tema.accento, c.tema.fondo, accesa);
            MemoryRenderBuffer::from_slice(&pixel, Fourcc::Abgr8888, (lato, lato), 1, Transform::Normal, None)
        });
        let pos = Point::from((x - lato / 2 - c.geo_o.loc.x, y - lato / 2 - c.geo_o.loc.y));
        if let Ok(e) = MemoryRenderBufferRenderElement::from_buffer(
            r,
            pos.to_f64().to_physical(c.scala),
            buf,
            None,
            None,
            None,
            Kind::Unspecified,
        ) {
            v.push(Elemento::Memoria(e));
        }
    }
}

struct Contesto {
    fessura: i32,
    geo_o: smithay::utils::Rectangle<i32, smithay::utils::Logical>,
    /// Il monitor in coordinate fisiche relative (per ritagliare).
    schermo: smithay::utils::Rectangle<i32, smithay::utils::Physical>,
    scala: Scale<f64>,
    attiva: Option<Window>,
    bersaglio: Option<Window>,
    sorgente: Option<Window>,
    tema: Tema,
    carattere: Option<ab_glyph::FontArc>,
    catturate: Vec<u64>,
}

/// Una finestra: bordi, barra del titolo (tranne a schermo intero e per le
/// app con la barra propria) e superfici. Durante un'animazione di misura
/// (una vicina chiusa: la tessera si allarga) si disegna con la tessera di
/// questo istante; il contenuto viene ritagliato a quella misura.
fn disegna_finestra<R: Renderer + ImportAll + ImportMem>(r: &mut R, st: &mut CoreWm, w: &Window, c: &Contesto, v: &mut Vec<Elemento<R>>)
where
    R::TextureId: Clone + Send + 'static,
{
    let Some(i) = st.indice(w) else { return };
    let finale = st.finestre[i].tessera;
    let moto = st.finestre[i].moto.aspetto(finale, st.anim_ms);
    let animata = (moto.dw != 0 || moto.dh != 0) && !st.finestre[i].schermo_intero;
    if animata {
        st.finestre[i].tessera = Rett::new(finale.x, finale.y, (finale.w + moto.dw).max(1), (finale.h + moto.dh).max(1));
    }
    disegna_finestra_dentro(r, st, w, c, v, finale.w, animata);
    if animata {
        if let Some(j) = st.indice(w) {
            st.finestre[j].tessera = finale;
        }
    }
}

fn disegna_finestra_dentro<R: Renderer + ImportAll + ImportMem>(
    r: &mut R,
    st: &mut CoreWm,
    w: &Window,
    c: &Contesto,
    v: &mut Vec<Elemento<R>>,
    larghezza_barra: i32,
    stirata: bool,
) where
    R::TextureId: Clone + Send + 'static,
{
    let Some(i) = st.indice(w) else { return };
    let (titolo, _) = CoreWm::titolo(w);
    let ambiente = crate::ambienti::host_da_titolo(&titolo).and_then(|h| st.ambienti.di(&h).cloned());
    let geo_o = c.geo_o;
    let scala = c.scala;
    // animazioni: spostamento e opacità di questo istante
    // (la misura è già quella dell'istante: qui serve lo spostamento)
    let moto = {
        let f = &st.finestre[i];
        let mut a = f.moto.aspetto(f.tessera, st.anim_ms);
        let fin = f.moto.aspetto(Rett::new(f.tessera.x, f.tessera.y, larghezza_barra, f.tessera.h), st.anim_ms);
        a.dx = fin.dx;
        a.dy = fin.dy;
        a
    };
    let rel = |x: i32, y: i32| Point::from((x + moto.dx - geo_o.loc.x, y + moto.dy - geo_o.loc.y));
    let alfa = if c.sorgente.as_ref() == Some(w) { 0.55 } else { 1.0 } * moto.alfa;
    // con un ambiente il contorno è più spesso; sta fuori dal contenuto, quindi
    // se cambia la finestra va ridisposta
    let sp = if ambiente.is_some() { 2 } else { 1 };
    if st.finestre[i].bordo != sp {
        st.finestre[i].bordo = sp;
        st.ridisponi = true;
    }
    let f = &mut st.finestre[i];

    if !f.schermo_intero {
        let a = Aspetto {
            // la barra si ridisegna solo alla misura finale: durante
            // l'animazione la stessa immagine si allarga
            larghezza: larghezza_barra.max(1),
            titolo,
            attiva: c.attiva.as_ref() == Some(w),
            fluttuante: f.fluttuante,
            massimizzata: f.massimizzata,
            bersaglio: c.bersaglio.as_ref() == Some(w),
            catturata: c.catturate.contains(&f.id),
            ambiente,
            gruppo: f.gruppo,
            scala_c: (scala.x * 100.0).round() as u32,
            gradiente: st.gradiente,
            gradiente_pulsanti: st.gradiente_pulsanti,
            sopra: st.sopra_pulsante.filter(|(id, _, _)| *id == f.id).map(|(_, p, _)| p),
            premuto: st.premuto_pulsante.filter(|(id, _)| *id == f.id).map(|(_, p)| p),
        };
        if f.ha_barra() && f.deco.as_ref().map(|(k, _)| k != &a).unwrap_or(true) {
            let pixel = decor::disegna(&a, &c.tema, c.carattere.as_ref());
            let buf = MemoryRenderBuffer::from_slice(&pixel, Fourcc::Abgr8888, a.misura_px(), 1, Transform::Normal, None);
            f.deco = Some((a.clone(), buf));
        }
        if let Some(z) = moto.zoom {
            disegna_zoom(r, st, i, w, c, z, alfa, v);
            return;
        }

        // contorno fuori dal contenuto: il client non ne viene coperto; con la
        // barra Next la racchiude anche lei (lati fino in cima e lato di sopra)
        let corpo = if f.ha_barra() { f.tessera } else { f.contorno() };
        let colore = if a.bersaglio || a.catturata {
            c.tema.critico
        } else if let Some(amb) = &a.ambiente {
            // il contorno dice sempre in che ambiente si sta lavorando
            amb.colore
        } else if a.attiva {
            c.tema.accento
        } else {
            c.tema.linea_inattiva
        };
        // con un ambiente il contorno è più spesso, per vederlo a colpo d'occhio
        let sp = f.bordo;
        // senza barra Next (app con la barra propria) il contorno chiude
        // anche il lato di sopra
        // angoli: tagliati in alto a sinistra e in basso a destra, arrotondati
        // negli altri due; con la barra Next gli angoli in alto sono della barra
        let (sm, ra) = (decor::SMUSSO, decor::RAGGIO);
        let alto = true;
        let (tl, tr) = if alto { (sm, ra) } else { (0, 0) };
        // gradiente (gradiente_finestre): chiaro in alto, scuro in basso; i lati
        // verticali sono divisi in strisce dal chiaro allo scuro
        let (c_alto, c_basso) = if st.gradiente == 0 { (colore, colore) } else { decor::estremi(colore, st.gradiente) };
        let strisce: i32 = if st.gradiente == 0 { 1 } else { 12 };
        let (y_alto, y_basso) = (corpo.y as f32, (corpo.y + corpo.h).max(corpo.y + 1) as f32);
        let tinta_a = |y: f32| decor::mescola(c_alto, c_basso, (y - y_alto) / (y_basso - y_alto));
        // Tutti i pezzi (lati, angoli, barra) si posizionano dallo stesso
        // punto in pixel fisici, l'angolo in alto a sinistra del contorno
        // arrotondato una volta: con le scale frazionarie arrotondare ogni
        // pezzo per conto suo li sfasa di un pixel (il lato destro non
        // combaciava più con l'angolo e con la barra).
        let base = rel(corpo.x, corpo.y).to_f64().to_physical(scala).to_i32_round::<i32>();
        let fis = |x: i32, y: i32| -> Point<f64, smithay::utils::Physical> {
            Point::from((base.x as f64 + (x - corpo.x) as f64 * scala.x, base.y as f64 + (y - corpo.y) as f64 * scala.y))
        };
        let mut lati: Vec<(Rett, crate::tema::Colore)> = Vec::new();
        for (k, (x, y0, h)) in [(corpo.x, corpo.y + tl, corpo.h - tl - ra), (corpo.x + corpo.w - sp, corpo.y + tr, corpo.h - tr - sm)]
            .into_iter()
            .enumerate()
        {
            let h = h.max(1);
            if strisce <= 1 {
                lati.push((Rett::new(x, y0, sp, h), tinta_a((2 * y0 + h) as f32 / 2.0)));
                continue;
            }
            // gradiente: un'immagine per lato, una riga di pixel per tinta
            // (prima 12 strisce a tinta unita per lato: una trentina di
            // elementi per finestra da comporre e confrontare a ogni fotogramma)
            let p0 = fis(x, y0).to_i32_round::<i32>();
            let p1 = fis(x + sp.max(1), y0 + h).to_i32_round::<i32>();
            let (pw, ph) = ((p1.x - p0.x).max(1), (p1.y - p0.y).max(1));
            let (ca, cb) = (tinta_a(y0 as f32), tinta_a((y0 + h) as f32));
            let chiave = (pw, ph, ca, cb);
            if f.lati_sfumati[k].as_ref().map(|(ch, _)| *ch != chiave).unwrap_or(true) {
                let mut pixel = Vec::with_capacity((pw * ph * 4) as usize);
                for riga in 0..ph {
                    let t = decor::mescola(ca, cb, (riga as f32 + 0.5) / ph as f32);
                    for _ in 0..pw {
                        pixel.extend_from_slice(&[t.0, t.1, t.2, 255]);
                    }
                }
                let buf = MemoryRenderBuffer::from_slice(&pixel, Fourcc::Abgr8888, (pw, ph), 1, Transform::Normal, None);
                f.lati_sfumati[k] = Some((chiave, buf));
            }
            if let Some((_, buf)) = &f.lati_sfumati[k] {
                if let Ok(e) = MemoryRenderBufferRenderElement::from_buffer(
                    r,
                    p0.to_f64(),
                    buf,
                    Some(alfa),
                    Some(smithay::utils::Rectangle::from_size((pw as f64, ph as f64).into())),
                    Some((sp.max(1), h).into()),
                    Kind::Unspecified,
                ) {
                    if let Some(e) = smithay::backend::renderer::element::utils::CropRenderElement::from_element(e, scala, c.schermo) {
                        v.push(Elemento::RitaglioMemoria(e));
                    }
                }
            }
        }
        lati.push((Rett::new(corpo.x + ra, corpo.y + corpo.h - sp, corpo.w - ra - sm, sp), c_basso));
        if alto {
            lati.push((Rett::new(corpo.x + sm, corpo.y, corpo.w - sm - ra, sp), c_alto));
        }
        if f.bordi.len() < lati.len() {
            f.bordi.resize_with(lati.len(), smithay::backend::renderer::element::solid::SolidColorBuffer::default);
        }
        for (k, (l, tinta)) in lati.iter().enumerate() {
            // misura in pixel fisici dai due bordi arrotondati (buffer a scala 1)
            let p0 = fis(l.x, l.y).to_i32_round::<i32>();
            let p1 = fis(l.x + l.w.max(1), l.y + l.h.max(1)).to_i32_round::<i32>();
            f.bordi[k].update(((p1.x - p0.x).max(1), (p1.y - p0.y).max(1)), tinta.f32());
            let e = SolidColorRenderElement::from_buffer(&f.bordi[k], p0, 1.0, alfa, Kind::Unspecified);
            if let Some(e) = smithay::backend::renderer::element::utils::CropRenderElement::from_element(e, scala, c.schermo) {
                v.push(Elemento::RitaglioTinta(e));
            }
        }
        // il tratto del contorno negli angoli (un buffer per angolo e finestra)
        let scala_c = (scala.x * 100.0).round() as u32;
        let mut angoli = vec![
            (decor::Angolo::BassoSinistra, corpo.x, corpo.y + corpo.h - ra),
            (decor::Angolo::BassoDestra, corpo.x + corpo.w - sm, corpo.y + corpo.h - sm),
        ];
        if alto {
            angoli.push((decor::Angolo::AltoSinistra, corpo.x, corpo.y));
            angoli.push((decor::Angolo::AltoDestra, corpo.x + corpo.w - ra, corpo.y));
        }
        for (k, (ang, ax, ay)) in angoli.into_iter().enumerate() {
            // angoli in alto del colore chiaro, in basso dello scuro
            let colore = if matches!(ang, decor::Angolo::AltoSinistra | decor::Angolo::AltoDestra) { c_alto } else { c_basso };
            let chiave = (ang, colore, sp, scala_c);
            if f.angoli.len() <= k {
                f.angoli.resize_with(k + 1, || None);
            }
            if f.angoli[k].as_ref().map(|(ch, _)| *ch != chiave).unwrap_or(true) {
                let (pixel, misura) = decor::angolo(ang, colore, sp, scala.x as f32);
                let buf = MemoryRenderBuffer::from_slice(&pixel, Fourcc::Abgr8888, misura, 1, Transform::Normal, None);
                f.angoli[k] = Some((chiave, buf));
            }
            if let Some((_, buf)) = &f.angoli[k] {
                let l = ang.lato();
                let (pw, ph) = decor::angolo_px(ang, scala.x as f32);
                if let Ok(e) = MemoryRenderBufferRenderElement::from_buffer(
                    r,
                    fis(ax, ay),
                    buf,
                    Some(alfa),
                    Some(smithay::utils::Rectangle::from_size((pw as f64, ph as f64).into())),
                    Some((l, l).into()),
                    Kind::Unspecified,
                ) {
                    if let Some(e) = smithay::backend::renderer::element::utils::CropRenderElement::from_element(e, scala, c.schermo) {
                        v.push(Elemento::RitaglioMemoria(e));
                    }
                }
            }
        }
        if let Some((k, buf)) = f.deco.as_ref().filter(|_| f.ha_barra()) {
            let (pw, ph) = k.misura_px();
            if let Ok(e) = MemoryRenderBufferRenderElement::from_buffer(
                r,
                fis(f.tessera.x, f.tessera.y),
                buf,
                Some(alfa),
                // tutto il buffer (in pixel fisici, scala 1)…
                Some(smithay::utils::Rectangle::from_size((pw as f64, ph as f64).into())),
                // …steso sulla misura logica della barra
                Some((f.tessera.w.max(1), BARRA).into()),
                Kind::Unspecified,
            ) {
                if let Some(e) = smithay::backend::renderer::element::utils::CropRenderElement::from_element(e, scala, c.schermo) {
                    v.push(Elemento::RitaglioMemoria(e));
                }
            }
        }
    }

    if let Some(z) = moto.zoom {
        disegna_zoom(r, st, i, w, c, z, alfa, v);
        return;
    }
    let Some(loc) = st.space.element_location(w) else { return };
    let origine = loc - w.geometry().loc;
    let posizione = rel(origine.x, origine.y).to_physical_precise_round(scala);
    let Some(superficie) = w.toplevel().map(|t| t.wl_surface().clone()) else { return };

    // menu e popup dell'app: liberi, possono uscire dalla finestra
    for (popup, scarto) in smithay::desktop::PopupManager::popups_for_surface(&superficie) {
        let p = posizione + (w.geometry().loc + scarto - popup.geometry().loc).to_physical_precise_round(scala);
        let el: Vec<WaylandSurfaceRenderElement<R>> =
            render_elements_from_surface_tree(r, popup.wl_surface(), p, scala, alfa, Kind::Unspecified);
        v.extend(el.into_iter().map(|e| {
            Elemento::Popup(smithay::backend::renderer::element::utils::RelocateRenderElement::from_element(
                e,
                (0, 0),
                smithay::backend::renderer::element::utils::Relocate::Relative,
            ))
        }));
    }

    // la finestra resta dentro il suo spazio: un'app che si allarga da sé
    // (foot quando cambia il carattere con Ctrl +/−) viene ritagliata, e
    // dentro il suo monitor (colonne a metà sul bordo). Gli angoli tagliati o
    // arrotondati si ottengono disegnando le righe vicino agli angoli come
    // strisce sempre più corte.
    let (corpo, intero, alto) = st
        .finestre
        .get(i)
        .map(|f| (f.corpo(), f.schermo_intero, !f.ha_barra()))
        .unwrap_or_default();
    let fisico = smithay::utils::Rectangle::<i32, smithay::utils::Logical>::new(rel(corpo.x, corpo.y), (corpo.w.max(1), corpo.h.max(1)).into())
        .to_physical_precise_round(scala);
    // durante un'animazione di misura (massimizza, ripristina, una vicina che
    // si chiude) il contenuto si stira sulla tessera di questo istante invece
    // di comparire tagliato o a scatti: il buffer dell'app ha già (o ha
    // ancora) la misura di un altro istante
    let g = w.geometry();
    let stira = stirata && g.size.w > 0 && g.size.h > 0 && (g.size.w != corpo.w || g.size.h != corpo.h);
    if stira && !intero {
        use smithay::backend::renderer::element::utils::{CropRenderElement, Relocate, RelocateRenderElement, RescaleRenderElement};
        let fattore = smithay::utils::Scale::from((corpo.w.max(1) as f64 / g.size.w as f64, corpo.h.max(1) as f64 / g.size.h as f64));
        let Some(ritaglio) = fisico.intersection(c.schermo) else { return };
        let origine = posizione + g.loc.to_physical_precise_round(scala);
        let el: Vec<WaylandSurfaceRenderElement<R>> =
            render_elements_from_surface_tree(r, &superficie, posizione, scala, alfa, Kind::Unspecified);
        for e in el {
            let stirato = RescaleRenderElement::from_element(e, origine, fattore);
            let messo = RelocateRenderElement::from_element(stirato, fisico.loc - origine, Relocate::Relative);
            if let Some(cr) = CropRenderElement::from_element(messo, scala, ritaglio) {
                v.push(Elemento::Miniatura(cr));
            }
        }
        return;
    }
    let mut strisce: Vec<smithay::utils::Rectangle<i32, smithay::utils::Physical>> = Vec::new();
    if intero {
        strisce.push(fisico);
    } else {
        use decor::{rientri, Angolo};
        let (bs, bd) = (rientri(Angolo::BassoSinistra, scala.x), rientri(Angolo::BassoDestra, scala.x));
        let (as_, ad) = if alto { (rientri(Angolo::AltoSinistra, scala.x), rientri(Angolo::AltoDestra, scala.x)) } else { (Vec::new(), Vec::new()) };
        let sopra = as_.len().max(ad.len()) as i32;
        let sotto = bs.len().max(bd.len()) as i32;
        let riga = |y: i32, sx: i32, dx: i32| {
            smithay::utils::Rectangle::<i32, smithay::utils::Physical>::new((fisico.loc.x + sx, y).into(), ((fisico.size.w - sx - dx).max(0), 1).into())
        };
        for k in 0..sopra.min(fisico.size.h / 2) {
            let (sx, dx) = (as_.get(k as usize).copied().unwrap_or(0), ad.get(k as usize).copied().unwrap_or(0));
            strisce.push(riga(fisico.loc.y + k, sx, dx));
        }
        let h_mezzo = fisico.size.h - sopra.min(fisico.size.h / 2) - sotto.min(fisico.size.h / 2);
        if h_mezzo > 0 {
            strisce.push(smithay::utils::Rectangle::new(
                (fisico.loc.x, fisico.loc.y + sopra.min(fisico.size.h / 2)).into(),
                (fisico.size.w, h_mezzo).into(),
            ));
        }
        for k in (0..sotto.min(fisico.size.h / 2)).rev() {
            let (sx, dx) = (bs.get(k as usize).copied().unwrap_or(0), bd.get(k as usize).copied().unwrap_or(0));
            strisce.push(riga(fisico.loc.y + fisico.size.h - 1 - k, sx, dx));
        }
    }
    let n = strisce.len();
    for (k, s) in strisce.into_iter().enumerate() {
        let Some(ritaglio) = s.intersection(c.schermo) else { continue };
        let el: Vec<WaylandSurfaceRenderElement<R>> =
            render_elements_from_surface_tree(r, &superficie, posizione, scala, alfa, Kind::Unspecified);
        for e in el {
            let Some(cr) = smithay::backend::renderer::element::utils::CropRenderElement::from_element(e, scala, ritaglio) else { continue };
            if n == 1 {
                v.push(Elemento::Ritaglio(cr));
                continue;
            }
            use smithay::backend::renderer::element::Element;
            let chiave = (cr.id().clone(), k as u32);
            if st.id_fette.len() > 8192 {
                st.id_fette.clear();
            }
            let id = st.id_fette.entry(chiave).or_insert_with(smithay::backend::renderer::element::Id::new).clone();
            v.push(Elemento::Fetta(Fetta { el: cr, id }));
        }
    }
}

/// Comparsa dalla barra: la finestra intera (barra Next e contenuto) ridotta
/// di `fattore` intorno a `centro`, senza contorni né angoli.
#[allow(clippy::too_many_arguments)]
fn disegna_zoom<R: Renderer + ImportAll + ImportMem>(
    r: &mut R,
    st: &mut CoreWm,
    i: usize,
    w: &Window,
    c: &Contesto,
    (fattore, (cx, cy)): (f64, (f64, f64)),
    alfa: f32,
    v: &mut Vec<Elemento<R>>,
) where
    R::TextureId: Clone + Send + 'static,
{
    use smithay::backend::renderer::element::utils::{CropRenderElement, Relocate, RelocateRenderElement, RescaleRenderElement};
    use smithay::utils::{Logical, Physical};
    let scala = c.scala;
    let o = c.geo_o.loc.to_f64();
    let f = &st.finestre[i];
    let t = f.tessera;
    let corpo = f.corpo();
    // angolo in alto a sinistra della tessera ridotta, relativo all'uscita
    let x0 = cx - t.w as f64 * fattore / 2.0 - o.x;
    let y0 = cy - t.h as f64 * fattore / 2.0 - o.y;
    if let Some((k, buf)) = f.deco.as_ref().filter(|_| f.ha_barra() && !f.schermo_intero) {
        let (pw, ph) = k.misura_px();
        let lw = ((t.w.max(1) as f64) * fattore).round().max(1.0) as i32;
        let lh = ((BARRA as f64) * fattore).round().max(1.0) as i32;
        if let Ok(e) = MemoryRenderBufferRenderElement::from_buffer(
            r,
            Point::<f64, Logical>::from((x0, y0)).to_physical(scala),
            buf,
            Some(alfa),
            Some(smithay::utils::Rectangle::from_size((pw as f64, ph as f64).into())),
            Some((lw, lh).into()),
            Kind::Unspecified,
        ) {
            if let Some(e) = CropRenderElement::from_element(e, scala, c.schermo) {
                v.push(Elemento::RitaglioMemoria(e));
            }
        }
    }
    let Some(superficie) = w.toplevel().map(|t| t.wl_surface().clone()) else { return };
    let g = w.geometry();
    let base = Point::<i32, Logical>::from((-g.loc.x, -g.loc.y)).to_physical_precise_round(scala);
    let cx0 = x0 + (corpo.x - t.x) as f64 * fattore;
    let cy0 = y0 + (corpo.y - t.y) as f64 * fattore;
    let dest: Point<i32, Physical> = Point::<f64, Logical>::from((cx0, cy0)).to_physical(scala).to_i32_round();
    let visibile = smithay::utils::Rectangle::<f64, Logical>::new(
        (cx0, cy0).into(),
        (corpo.w.max(1) as f64 * fattore, corpo.h.max(1) as f64 * fattore).into(),
    )
    .to_physical(scala)
    .to_i32_round();
    let Some(ritaglio) = visibile.intersection(c.schermo) else { return };
    let el: Vec<WaylandSurfaceRenderElement<R>> = render_elements_from_surface_tree(r, &superficie, base, scala, alfa, Kind::Unspecified);
    for x in el {
        let ridotta = RescaleRenderElement::from_element(x, Point::from((0, 0)), fattore);
        let spostata = RelocateRenderElement::from_element(ridotta, dest, Relocate::Relative);
        if let Some(cr) = CropRenderElement::from_element(spostata, scala, ritaglio) {
            v.push(Elemento::Miniatura(cr));
        }
    }
}

fn cursore<R: Renderer + ImportAll + ImportMem>(r: &mut R, st: &mut CoreWm, o: &Output, scala: Scale<f64>, v: &mut Vec<Elemento<R>>)
where
    R::TextureId: Clone + Send + 'static,
{
    let Some(p) = st.seat.get_pointer() else { return };
    let geo_o = st.space.output_geometry(o).unwrap_or_default();
    let pos = p.current_location();
    if !geo_o.to_f64().contains(pos) {
        return;
    }
    let rel = pos - geo_o.loc.to_f64();
    // la superficie del cursore di un client può essere morta: si torna alla freccia
    if let CursorImageStatus::Surface(s) = &st.cursore {
        if !smithay::utils::IsAlive::alive(s) {
            st.cursore = CursorImageStatus::default_named();
        }
    }
    match st.cursore.clone() {
        CursorImageStatus::Hidden => {}
        CursorImageStatus::Surface(s) => {
            let punta = with_states(&s, |stati| {
                stati
                    .data_map
                    .get::<Mutex<CursorImageAttributes>>()
                    .map(|a| a.lock().unwrap().hotspot)
                    .unwrap_or_default()
            });
            let el: Vec<WaylandSurfaceRenderElement<R>> = render_elements_from_surface_tree(
                r,
                &s,
                (rel - punta.to_f64()).to_physical(scala).to_i32_round(),
                scala,
                1.0,
                Kind::Cursor,
            );
            v.extend(el.into_iter().map(Elemento::Superficie));
        }
        CursorImageStatus::Named(nome) => {
            // ION decide il cursore sui bordi e mentre sposta una finestra
            let icona = match &st.trascina {
                Some(t) if t.mosso && t.modo == crate::state::ModoTrascina::Sposta => smithay::input::pointer::CursorIcon::Grabbing,
                Some(t) if t.mosso && t.modo == crate::state::ModoTrascina::Divisione => smithay::input::pointer::CursorIcon::ColResize,
                _ => st.sul_bordo.map(crate::cursori::per_bordo).unwrap_or(nome),
            };
            let fase = crate::cursori::fase(icona, st.avvio);
            // cursore grande (accessibilità): si disegna a una scala più alta
            let k = st.a11y.cursore / crate::cursori::LATO;
            let chiave = (icona, fase, (scala.x * k * 100.0).round() as u32);
            if !st.cursori.contains_key(&chiave) {
                // le forme animate tengono tutte le fasi; le altre, una sola per scala
                if st.cursori.len() > 64 {
                    st.cursori.clear();
                }
                st.cursori.insert(chiave, crate::cursori::disegna(&st.tema, icona, fase, scala.x * k));
            }
            if let Some((buf, px, punta)) = st.cursori.get(&chiave) {
                let lato = st.a11y.cursore.round();
                let punta = (punta.0 * k, punta.1 * k);
                if let Ok(e) = MemoryRenderBufferRenderElement::from_buffer(
                    r,
                    (rel - Point::from(punta)).to_physical(scala),
                    buf,
                    None,
                    Some(smithay::utils::Rectangle::from_size((px.0 as f64, px.1 as f64).into())),
                    Some((lato as i32, lato as i32).into()),
                    Kind::Cursor,
                ) {
                    v.push(Elemento::Memoria(e));
                }
            }
        }
    }
}

/// Sotto il cursore, durante un trascinamento: l'icona che l'app ha dato al
/// drag and drop o, se non ne ha data una, un elemento di Core:WM con il tipo
/// di contenuto (file, testo, immagine); spostando una tessera con il mouse,
/// il simbolo della finestra.
/// Dopo mezzo secondo sopra un pulsante della barra, sotto il pulsante
/// compare un suggerimento con la sua funzione.
fn fumetto_pulsante<R: Renderer + ImportAll + ImportMem>(
    r: &mut R,
    st: &mut CoreWm,
    geo_o: smithay::utils::Rectangle<i32, smithay::utils::Logical>,
    scala: Scale<f64>,
    v: &mut Vec<Elemento<R>>,
) where
    R::TextureId: Clone + Send + 'static,
{
    let Some((id, parte, da)) = st.sopra_pulsante else { return };
    if da.elapsed().as_millis() < 500 || st.premuto_pulsante.is_some() || st.trascina.is_some() {
        return;
    }
    let Some(f) = st.finestre.iter().find(|f| f.id == id) else { return };
    let (fluttua, minimizza, massimizza, chiudi) = crate::decor::pulsanti(f.tessera.w);
    let b = match parte {
        crate::decor::Parte::Fluttua => fluttua,
        crate::decor::Parte::Minimizza => minimizza,
        crate::decor::Parte::Massimizza => massimizza,
        crate::decor::Parte::Chiudi => chiudi,
        crate::decor::Parte::Titolo => return,
    };
    let it = st.lingua.starts_with("it");
    let dialogo = parte == crate::decor::Parte::Fluttua && f.fluttuante && !st.dialoghi_liberi && st.indice(&f.window).and_then(|i| st.indice_genitore(i)).is_some();
    let testo = if dialogo {
        crate::decor::testo_aggancio(f.staccata, it)
    } else {
        crate::decor::testo_pulsante(parte, f.fluttuante, f.massimizzata, it)
    }
    .to_string();
    let (bx, by) = (f.tessera.x + b.x + b.w / 2, f.tessera.y + b.y + b.h + 6);
    if !geo_o.contains((bx, by)) {
        return;
    }
    let chiave = (testo.clone(), (scala.x * 100.0).round() as u32);
    if st.fumetto.as_ref().map(|(k, _, _)| k != &chiave).unwrap_or(true) {
        let (pixel, misura) = crate::decor::fumetto(&testo, &st.tema, st.carattere.as_ref(), scala.x as f32);
        let buf = MemoryRenderBuffer::from_slice(&pixel, Fourcc::Abgr8888, misura, 1, Transform::Normal, None);
        st.fumetto = Some((chiave, buf, misura));
    }
    let Some((_, buf, (pw, ph))) = &st.fumetto else { return };
    let (lw, lh) = ((*pw as f64 / scala.x).round() as i32, (*ph as f64 / scala.x).round() as i32);
    // centrato sul pulsante, dentro il monitor
    let x = (bx - lw / 2).clamp(geo_o.loc.x + 4, (geo_o.loc.x + geo_o.size.w - lw - 4).max(geo_o.loc.x));
    let pos = Point::<i32, smithay::utils::Logical>::from((x - geo_o.loc.x, by - geo_o.loc.y));
    if let Ok(el) = MemoryRenderBufferRenderElement::from_buffer(
        r,
        pos.to_f64().to_physical(scala),
        buf,
        None,
        Some(smithay::utils::Rectangle::from_size((*pw as f64, *ph as f64).into())),
        Some((lw.max(1), lh.max(1)).into()),
        Kind::Unspecified,
    ) {
        v.push(Elemento::Memoria(el));
    }
}

fn sotto_il_mouse<R: Renderer + ImportAll + ImportMem>(
    r: &mut R,
    st: &mut CoreWm,
    rel: Point<f64, smithay::utils::Logical>,
    scala: Scale<f64>,
    v: &mut Vec<Elemento<R>>,
) where
    R::TextureId: Clone + Send + 'static,
{
    use crate::decor::{Trascinato, LATO_TRASCINATO};
    // un drag and drop finito senza che l'app lo dica (sorgente distrutta,
    // annullato): niente più presa del puntatore, niente elemento
    if st.trascinamento.is_some() && !st.seat.get_pointer().map(|p| p.is_grabbed()).unwrap_or(false) {
        st.trascinamento = None;
    }
    // copia o collega (Ctrl, Alt o Ctrl+Shift): un distintivo sull'angolo
    // dell'icona trascinata; senza (sposta) niente
    if st.trascinamento.is_some() {
        let m = st.seat.get_keyboard().map(|k| k.modifier_state()).unwrap_or_default();
        if let Some(forma) = crate::cursori::distintivo_per_tasti(m.ctrl, m.shift, m.alt) {
            let chiave = (forma, crate::cursori::FASE_DISTINTIVO, (scala.x * 100.0).round() as u32);
            if !st.cursori.contains_key(&chiave) {
                st.cursori.insert(chiave, crate::cursori::distintivo_trascinamento(&st.tema, forma, scala.x));
            }
            if let Some((buf, px, centro)) = st.cursori.get(&chiave) {
                let lato = crate::cursori::LATO_DISTINTIVO as i32;
                // sul bordo alto dell'icona (che pende in basso a destra della
                // punta), a destra della freccia del cursore
                let pos = rel + Point::from((30.0, 12.0)) - Point::from(*centro);
                if let Ok(e) = MemoryRenderBufferRenderElement::from_buffer(
                    r,
                    pos.to_physical(scala),
                    buf,
                    None,
                    Some(smithay::utils::Rectangle::from_size((px.0 as f64, px.1 as f64).into())),
                    Some((lato, lato).into()),
                    Kind::Unspecified,
                ) {
                    v.push(Elemento::Memoria(e));
                }
            }
        }
    }
    let tipo = match &st.trascinamento {
        Some(t) => {
            if let Some(icona) = t.icona.as_ref().filter(|s| smithay::utils::IsAlive::alive(*s)) {
                let el: Vec<WaylandSurfaceRenderElement<R>> = render_elements_from_surface_tree(
                    r,
                    icona,
                    (rel + t.scarto.to_f64()).to_physical(scala).to_i32_round(),
                    scala,
                    1.0,
                    Kind::Unspecified,
                );
                v.extend(el.into_iter().map(Elemento::Superficie));
                return;
            }
            t.tipo
        }
        None => {
            // una tessera spostata con il mouse (le fluttuanti seguono già il mouse)
            let tessera = st.trascina.as_ref().filter(|t| t.mosso && t.modo == crate::state::ModoTrascina::Sposta).and_then(|t| {
                st.indice(&t.window).map(|i| !st.finestre[i].fluttuante)
            });
            if tessera != Some(true) {
                return;
            }
            Trascinato::Finestra
        }
    };
    if st.elemento_trascina.as_ref().map(|(k, _)| *k != tipo).unwrap_or(true) {
        let px = crate::decor::trascinato(tipo, &st.tema);
        let buf = MemoryRenderBuffer::from_slice(&px, Fourcc::Abgr8888, (LATO_TRASCINATO, LATO_TRASCINATO), 1, Transform::Normal, None);
        st.elemento_trascina = Some((tipo, buf));
    }
    if let Some((_, buf)) = &st.elemento_trascina {
        // in basso a destra della punta, come un'etichetta attaccata al cursore
        if let Ok(e) = MemoryRenderBufferRenderElement::from_buffer(
            r,
            (rel + Point::from((12.0, 14.0))).to_physical(scala),
            buf,
            Some(0.95),
            None,
            None,
            Kind::Unspecified,
        ) {
            v.push(Elemento::Memoria(e));
        }
    }
}

/// Le miniature della vista delle finestre, con barra e cornice, su un velo
/// che copre lo spazio di lavoro.
/// Il nido degli spazi: sette esagoni grandi con le miniature delle finestre
/// di ogni spazio, il numero e il nome; la scelta è accesa.
fn nido<R: Renderer + ImportAll + ImportMem>(r: &mut R, st: &mut CoreWm, _o: &Output, c: &Contesto, v: &mut Vec<Elemento<R>>)
where
    R::TextureId: Clone + Send + 'static,
{
    use smithay::backend::renderer::element::utils::{CropRenderElement, Relocate, RelocateRenderElement, RescaleRenderElement};
    use smithay::utils::{Logical, Physical, Rectangle};
    let Some((g, area)) = st.geometria_nido() else { return };
    let Some(mut n) = st.nido.take() else { return };
    let scala = c.scala;
    let sc = scala.x as f32;
    let geo_o = c.geo_o;
    let rel = |x: f64, y: f64| Point::<f64, Logical>::from((x - geo_o.loc.x as f64, y - geo_o.loc.y as f64));
    let attivo = st.numero_attivo();
    let rapporto = area.w.max(1) as f64 / area.h.max(1) as f64;
    let raggio_px = (g.raggio * scala.x) as f32;
    let chiave_r = raggio_px.round() as i32;
    let sc_c = (scala.x * 100.0).round() as u32;
    let it = st.lingua.starts_with("it");

    // suggerimento in alto
    let testo = match (n.portata.is_some(), n.tenuto, it) {
        (true, _, true) => "SPOSTA LA FINESTRA · LASCIALA SULLO SPAZIO DOVE VA · ESC ANNULLA".to_string(),
        (true, _, false) => "MOVE THE WINDOW · DROP IT ON THE WORKSPACE IT GOES TO · ESC CANCELS".to_string(),
        (false, true, true) => "SPAZI DI LAVORO · VERSO UNO SPAZIO E RILASCIA · ESC ANNULLA".to_string(),
        (false, true, false) => "WORKSPACES · MOVE TOWARDS ONE AND RELEASE · ESC CANCELS".to_string(),
        (false, false, true) => "SPAZI DI LAVORO · CLIC, 1–7 O FRECCE E INVIO · ESC".to_string(),
        (false, false, false) => "WORKSPACES · CLICK, 1–7 OR ARROWS AND ENTER · ESC".to_string(),
    };
    let chiave = (testo.clone(), sc_c);
    if n.aiuto.as_ref().map(|(k, _, _)| k != &chiave).unwrap_or(true) {
        let (pixel, misura) = crate::decor::riga_di_testo(&testo, c.tema.testo, c.carattere.as_ref(), 12.0, 20, sc);
        let buf = MemoryRenderBuffer::from_slice(&pixel, Fourcc::Abgr8888, misura, 1, Transform::Normal, None);
        n.aiuto = Some((chiave, buf, misura));
    }
    if let Some((_, buf, (pw, ph))) = &n.aiuto {
        let lw = (*pw as f64 / scala.x).round();
        if let Ok(el) = MemoryRenderBufferRenderElement::from_buffer(
            r,
            rel(area.x as f64 + (area.w as f64 - lw) / 2.0, area.y as f64 + 14.0).to_physical(scala),
            buf,
            None,
            Some(Rectangle::from_size((*pw as f64, *ph as f64).into())),
            Some((lw.max(1.0) as i32, 20).into()),
            Kind::Unspecified,
        ) {
            v.push(Elemento::Memoria(el));
        }
    }

    // la finestra portata: un'anteprima sotto il puntatore, sopra tutto
    if let Some((w, _)) = n.portata.clone() {
        if let Some(f) = st.finestra(&w) {
            let corpo = f.corpo();
            let fattore = (g.raggio * 1.1 / corpo.w.max(1) as f64).min(g.raggio * 0.8 / corpo.h.max(1) as f64).min(1.0);
            let (pw, ph) = (corpo.w as f64 * fattore, corpo.h as f64 * fattore);
            let (x0, y0) = (n.puntatore.x - pw / 2.0, n.puntatore.y - ph / 2.0);
            // cornice accesa (4 lati da 2 px)
            let lati = [
                (x0 - 2.0, y0 - 2.0, pw + 4.0, 2.0),
                (x0 - 2.0, y0 + ph, pw + 4.0, 2.0),
                (x0 - 2.0, y0, 2.0, ph),
                (x0 + pw, y0, 2.0, ph),
            ];
            for (k, (x, y, lw, lh)) in lati.into_iter().enumerate() {
                let buf = n.cornice.get_or_insert_with(Default::default);
                buf[k].update(((lw.round() as i32).max(1), (lh.round() as i32).max(1)), c.tema.accento.f32());
                let pos = rel(x, y).to_physical(scala).to_i32_round();
                v.push(Elemento::Tinta(SolidColorRenderElement::from_buffer(&buf[k], pos, scala, 1.0, Kind::Unspecified)));
            }
            if let Some(superficie) = w.toplevel().map(|t| t.wl_surface().clone()) {
                let gw = w.geometry();
                let base = Point::<i32, Logical>::from((-gw.loc.x, -gw.loc.y)).to_physical_precise_round(scala);
                let el: Vec<WaylandSurfaceRenderElement<R>> =
                    render_elements_from_surface_tree(r, &superficie, base, scala, 0.85, Kind::Unspecified);
                let dest: Point<i32, Physical> = rel(x0, y0).to_physical(scala).to_i32_round();
                let ritaglio: Rectangle<i32, Physical> =
                    Rectangle::<f64, Logical>::new(rel(x0, y0), (pw.max(1.0), ph.max(1.0)).into()).to_physical(scala).to_i32_round();
                for x in el {
                    let ridotta = RescaleRenderElement::from_element(x, Point::from((0, 0)), fattore);
                    let spostata = RelocateRenderElement::from_element(ridotta, dest, Relocate::Relative);
                    if let Some(cr) = CropRenderElement::from_element(spostata, scala, ritaglio) {
                        v.push(Elemento::Miniatura(cr));
                    }
                }
            }
        }
    }

    // etichette e contorni sopra; miniature in mezzo; fondi degli esagoni sotto
    let mut fondi: Vec<Elemento<R>> = Vec::new();
    let mut mini: Vec<Elemento<R>> = Vec::new();
    for k in 1..=7u32 {
        let (cx, cy) = g.centro(k);
        let scelto = n.scelta == Some(k);
        let corrente = k == attivo;
        let nome = st.nomi_spazi.get(&k).cloned().unwrap_or_default();
        let riga = st.riga(k, &n.uscita);
        let finestre: Vec<usize> = (0..st.finestre.len())
            .filter(|&i| st.finestre[i].spazio == riga && st.finestre[i].verificata && !st.finestre[i].minimizzata)
            .collect();

        // contorno (stato: 0 normale, 1 corrente, 2 scelto)
        let stato: u8 = if scelto { 2 } else if corrente { 1 } else { 0 };
        let (col, alfa, spessore) = match stato {
            2 => (c.tema.accento, 1.0, 3.0 * sc),
            1 => (c.tema.accento, 0.55, 1.6 * sc),
            _ => (c.tema.linea_inattiva, 1.0, 1.4 * sc),
        };
        let buf_c = n.esagoni.entry((stato, chiave_r, sc_c)).or_insert_with(|| {
            let (pixel, misura) = crate::decor::esagono_piatto(raggio_px, None, Some((col, alfa, spessore)));
            MemoryRenderBuffer::from_slice(&pixel, Fourcc::Abgr8888, misura, 1, Transform::Normal, None)
        });
        let (pw, ph) = {
            let lw = 2.0 * raggio_px + spessore + 2.0;
            let lh = 3f32.sqrt() * raggio_px + spessore + 2.0;
            (lw.ceil() as f64, lh.ceil() as f64)
        };
        let (lw, lh) = (pw / scala.x, ph / scala.y);
        if let Ok(el) = MemoryRenderBufferRenderElement::from_buffer(
            r,
            rel(cx - lw / 2.0, cy - lh / 2.0).to_physical(scala),
            buf_c,
            None,
            Some(Rectangle::from_size((pw, ph).into())),
            Some(((lw.round() as i32).max(1), (lh.round() as i32).max(1)).into()),
            Kind::Unspecified,
        ) {
            v.push(Elemento::Memoria(el));
        }
        // fondo
        let stato_f: u8 = if scelto { 12 } else { 10 };
        let fondo = if scelto { (c.tema.accento, 0.14) } else { (c.tema.pannello, 0.92) };
        let buf_f = n.esagoni.entry((stato_f, chiave_r, sc_c)).or_insert_with(|| {
            let (pixel, misura) = crate::decor::esagono_piatto(raggio_px, Some(fondo), None);
            MemoryRenderBuffer::from_slice(&pixel, Fourcc::Abgr8888, misura, 1, Transform::Normal, None)
        });
        let (pfw, pfh) = ((2.0 * raggio_px + 2.0).ceil() as f64, (3f32.sqrt() * raggio_px + 2.0).ceil() as f64);
        let (lfw, lfh) = (pfw / scala.x, pfh / scala.y);
        if let Ok(el) = MemoryRenderBufferRenderElement::from_buffer(
            r,
            rel(cx - lfw / 2.0, cy - lfh / 2.0).to_physical(scala),
            buf_f,
            None,
            Some(Rectangle::from_size((pfw, pfh).into())),
            Some(((lfw.round() as i32).max(1), (lfh.round() as i32).max(1)).into()),
            Kind::Unspecified,
        ) {
            fondi.push(Elemento::Memoria(el));
        }

        // etichetta: numero e nome sopra il riquadro
        let testo = if nome.is_empty() { format!("{k}") } else { format!("{k} · {}", nome.to_uppercase()) };
        let colore_t = if scelto || corrente { c.tema.accento } else { c.tema.testo };
        let chiave_t = (testo.clone(), scelto || corrente, sc_c);
        let rifare = n.etichette.get(&k).map(|(ch, _, _)| ch != &chiave_t).unwrap_or(true);
        if rifare {
            let (pixel, misura) = crate::decor::riga_di_testo(&testo, colore_t, c.carattere.as_ref(), 15.0, 24, sc);
            let buf = MemoryRenderBuffer::from_slice(&pixel, Fourcc::Abgr8888, misura, 1, Transform::Normal, None);
            n.etichette.insert(k, (chiave_t, buf, misura));
        }
        let interno = g.interno(k, rapporto);
        if let Some((_, buf, (tw, th))) = n.etichette.get(&k) {
            let lw = *tw as f64 / scala.x;
            if let Ok(el) = MemoryRenderBufferRenderElement::from_buffer(
                r,
                rel(cx - lw / 2.0, interno.y as f64 - 28.0).to_physical(scala),
                buf,
                None,
                Some(Rectangle::from_size((*tw as f64, *th as f64).into())),
                Some(((lw.round() as i32).max(1), 24).into()),
                Kind::Unspecified,
            ) {
                v.push(Elemento::Memoria(el));
            }
        }

        // miniature: le tessere dello spazio ridotte nel riquadro, rispetto
        // all'area del monitor dove la riga sta (anche se è nascosta)
        let area = st.area_di_riga(riga).unwrap_or(area);
        let fattore = (interno.w as f64 / area.w.max(1) as f64).min(interno.h as f64 / area.h.max(1) as f64);
        let ritaglio: Rectangle<i32, Physical> =
            Rectangle::<i32, Logical>::new((interno.x - geo_o.loc.x, interno.y - geo_o.loc.y).into(), (interno.w.max(1), interno.h.max(1)).into())
                .to_physical_precise_round(scala);
        // dall'alto in basso: fluttuanti sopra le tessere
        let mut ordine = finestre.clone();
        ordine.sort_by_key(|&i| (!st.finestre[i].fluttuante, !st.finestre[i].massimizzata));
        for i in ordine {
            let f = &st.finestre[i];
            let w = f.window.clone();
            if n.portata.as_ref().map(|(p, _)| p == &w).unwrap_or(false) {
                continue; // è sotto il puntatore
            }
            let corpo = f.corpo();
            let Some(superficie) = w.toplevel().map(|t| t.wl_surface().clone()) else { continue };
            let gw = w.geometry();
            let base = Point::<i32, Logical>::from((-gw.loc.x, -gw.loc.y)).to_physical_precise_round(scala);
            let el: Vec<WaylandSurfaceRenderElement<R>> =
                render_elements_from_surface_tree(r, &superficie, base, scala, 1.0, Kind::Unspecified);
            let dx = interno.x as f64 + (corpo.x - area.x) as f64 * fattore;
            let dy = interno.y as f64 + (corpo.y - area.y) as f64 * fattore;
            let dest: Point<i32, Physical> = rel(dx, dy).to_physical(scala).to_i32_round();
            // ritagliata alla sua tessera: una finestra nascosta non ha ancora
            // ridisegnato il buffer alla misura nuova e uscirebbe sulle altre
            let propria: Rectangle<i32, Physical> = Rectangle::<f64, Logical>::new(
                rel(dx, dy),
                ((corpo.w as f64 * fattore).max(1.0), (corpo.h as f64 * fattore).max(1.0)).into(),
            )
            .to_physical(scala)
            .to_i32_round();
            let Some(taglio) = ritaglio.intersection(propria) else { continue };
            for x in el {
                let ridotta = RescaleRenderElement::from_element(x, Point::from((0, 0)), fattore);
                let spostata = RelocateRenderElement::from_element(ridotta, dest, Relocate::Relative);
                if let Some(cr) = CropRenderElement::from_element(spostata, scala, taglio) {
                    mini.push(Elemento::Miniatura(cr));
                }
            }
        }
    }
    v.extend(mini);
    v.extend(fondi);

    // velo su tutto lo schermo
    let gsz = geo_o.size;
    n.velo.update((gsz.w, gsz.h), {
        let mut col = c.tema.fondo.f32();
        col[3] = 0.9;
        col
    });
    v.push(Elemento::Tinta(SolidColorRenderElement::from_buffer(&n.velo, (0, 0), scala, 1.0, Kind::Unspecified)));
    st.nido = Some(n);
}

fn esposizione<R: Renderer + ImportAll + ImportMem>(r: &mut R, st: &mut CoreWm, o: &Output, c: &Contesto, v: &mut Vec<Elemento<R>>)
where
    R::TextureId: Clone + Send + 'static,
{
    use smithay::backend::renderer::element::utils::{CropRenderElement, Relocate, RelocateRenderElement, RescaleRenderElement};
    use smithay::utils::{Logical, Physical, Rectangle};
    let uscente = st.esposizione.is_none();
    let Some(mut e) = (if uscente { st.esposizione_uscente.take() } else { st.esposizione.take() }) else { return };
    let celle = st.celle_di(&e);
    // apertura e chiusura: le miniature partono dal posto delle finestre
    // (e ci tornano), il velo e le scritte sfumano
    let p = e.avanzamento(st.anim_ms);
    let pf = p as f32;
    let scala = c.scala;
    let geo_o = c.geo_o;
    let rel = |x: i32, y: i32| Point::<i32, Logical>::from((x - geo_o.loc.x, y - geo_o.loc.y));
    let scelta = e.ordine.get(e.scelta).copied();
    let sc = scala.x as f32;

    // suggerimento in alto
    let it = st.lingua.starts_with("it");
    let testo = if it {
        format!("FINESTRE · TAB / FRECCE SCELGONO · INVIO APRE · S ORDINA PER APP ({}) · ESC", if e.per_app { "SÌ" } else { "NO" })
    } else {
        format!("WINDOWS · TAB / ARROWS SELECT · ENTER OPENS · S SORT BY APP ({}) · ESC", if e.per_app { "ON" } else { "OFF" })
    };
    let chiave = (testo.clone(), (scala.x * 100.0) as u32);
    if e.aiuto.as_ref().map(|(k, _, _)| k != &chiave).unwrap_or(true) {
        let (pixel, misura) = crate::decor::riga_di_testo(&testo, c.tema.testo, c.carattere.as_ref(), 12.0, 20, sc);
        let buf = MemoryRenderBuffer::from_slice(&pixel, Fourcc::Abgr8888, misura, 1, Transform::Normal, None);
        e.aiuto = Some((chiave, buf, misura));
    }
    if let Some((_, buf, (pw, ph))) = &e.aiuto {
        let lw = (*pw as f64 / scala.x).round() as i32;
        let a = st.area_di(o);
        let pos = rel(a.x + (a.w - lw) / 2, a.y + 14);
        if let Ok(el) = MemoryRenderBufferRenderElement::from_buffer(
            r,
            pos.to_f64().to_physical(scala),
            buf,
            Some(pf),
            Some(Rectangle::from_size((*pw as f64, *ph as f64).into())),
            Some((lw.max(1), 20).into()),
            Kind::Unspecified,
        ) {
            v.push(Elemento::Memoria(el));
        }
    }

    for cella in &celle {
        let Some(i) = st.finestre.iter().position(|f| f.id == cella.id) else { continue };
        let w = st.finestre[i].window.clone();
        let (titolo, _) = CoreWm::titolo(&w);
        let attiva = Some(cella.id) == scelta;
        let m0 = cella.miniatura;
        let corpo0 = Rett::new(m0.x, m0.y + crate::esposizione::BARRA_MINI, m0.w, m0.h - crate::esposizione::BARRA_MINI);
        // dove sta ora la finestra (le ridotte compaiono sul posto)
        let vera = {
            let f = &st.finestre[i];
            let c = f.corpo();
            let d = f.moto.posizione(f.tessera, st.anim_ms);
            Rett::new(c.x + d.x - f.tessera.x, c.y + d.y - f.tessera.y, c.w, c.h)
        };
        let da = if st.finestre[i].minimizzata || p >= 1.0 { corpo0 } else { vera };
        let corpo = crate::animazioni::interpola(da, corpo0, p);
        let fattore = if da == corpo0 { cella.fattore } else { 1.0 + (cella.fattore - 1.0) * p };
        let m = Rett::new(corpo.x, corpo.y - crate::esposizione::BARRA_MINI, corpo.w, corpo.h + crate::esposizione::BARRA_MINI);
        let alfa_mini = if st.finestre[i].minimizzata { pf } else { 1.0 };

        // barra della miniatura
        let a = Aspetto {
            larghezza: m.w.max(1),
            titolo,
            attiva,
            fluttuante: st.finestre[i].fluttuante,
            massimizzata: st.finestre[i].massimizzata,
            bersaglio: false,
            catturata: false,
            ambiente: None,
            gruppo: false,
            scala_c: (scala.x * 100.0).round() as u32,
            gradiente: st.gradiente,
            gradiente_pulsanti: st.gradiente_pulsanti,
            sopra: None,
            premuto: None,
        };
        let rifare = e.barre.get(&cella.id).map(|(k, _)| k != &a).unwrap_or(true);
        if rifare {
            let pixel = decor::disegna(&a, &c.tema, c.carattere.as_ref());
            let buf = MemoryRenderBuffer::from_slice(&pixel, Fourcc::Abgr8888, a.misura_px(), 1, Transform::Normal, None);
            e.barre.insert(cella.id, (a.clone(), buf));
        }
        // cornice: accesa sulla scelta
        let colore = if attiva { c.tema.accento } else { c.tema.linea_inattiva };
        let sp = if attiva { 2 } else { 1 };
        let lati = [
            Rett::new(corpo.x - sp, corpo.y, sp, corpo.h + sp),
            Rett::new(corpo.x + corpo.w, corpo.y, sp, corpo.h + sp),
            Rett::new(corpo.x - sp, corpo.y + corpo.h, corpo.w + 2 * sp, sp),
            Rett::new(corpo.x - sp, m.y, sp, crate::esposizione::BARRA_MINI),
        ];
        let cornice = e.cornici.entry(cella.id).or_default();
        for (k, l) in lati.iter().enumerate() {
            cornice[k].update((l.w.max(1), l.h.max(1)), colore.f32());
            v.push(Elemento::Tinta(SolidColorRenderElement::from_buffer(
                &cornice[k],
                rel(l.x, l.y).to_physical_precise_round(scala),
                scala,
                alfa_mini,
                Kind::Unspecified,
            )));
        }
        if let Some((k, buf)) = e.barre.get(&cella.id) {
            let (pw, ph) = k.misura_px();
            if let Ok(el) = MemoryRenderBufferRenderElement::from_buffer(
                r,
                rel(m.x, m.y).to_f64().to_physical(scala),
                buf,
                Some(alfa_mini),
                Some(Rectangle::from_size((pw as f64, ph as f64).into())),
                Some((m.w.max(1), BARRA).into()),
                Kind::Unspecified,
            ) {
                v.push(Elemento::Memoria(el));
            }
        }

        // la finestra vera, ridotta (senza ombre: si ritaglia sulla geometria)
        let Some(superficie) = w.toplevel().map(|t| t.wl_surface().clone()) else { continue };
        let g = w.geometry();
        let base = Point::<i32, Logical>::from((-g.loc.x, -g.loc.y)).to_physical_precise_round(scala);
        let alfa = if st.finestre[i].minimizzata { 0.55 * alfa_mini } else { 1.0 };
        let el: Vec<WaylandSurfaceRenderElement<R>> = render_elements_from_surface_tree(r, &superficie, base, scala, alfa, Kind::Unspecified);
        let dest: Point<i32, Physical> = rel(corpo.x, corpo.y).to_physical_precise_round(scala);
        let ritaglio: Rectangle<i32, Physical> =
            Rectangle::<i32, Logical>::new(rel(corpo.x, corpo.y), (corpo.w.max(1), corpo.h.max(1)).into()).to_physical_precise_round(scala);
        for x in el {
            let ridotta = RescaleRenderElement::from_element(x, Point::from((0, 0)), fattore);
            let spostata = RelocateRenderElement::from_element(ridotta, dest, Relocate::Relative);
            if let Some(cr) = CropRenderElement::from_element(spostata, scala, ritaglio) {
                v.push(Elemento::Miniatura(cr));
            }
        }
    }

    // velo sopra lo spazio di lavoro
    let g = geo_o.size;
    e.velo.update((g.w, g.h), {
        let mut col = c.tema.fondo.f32();
        col[3] = 0.92;
        col
    });
    v.push(Elemento::Tinta(SolidColorRenderElement::from_buffer(&e.velo, (0, 0), scala, pf, Kind::Unspecified)));
    if uscente {
        st.esposizione_uscente = Some(e);
    } else {
        st.esposizione = Some(e);
    }
}
