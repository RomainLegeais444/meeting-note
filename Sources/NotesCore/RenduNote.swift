import Foundation

/// Produit `note.html` : une page autonome (aucun réseau), bibliothèques intégrées en ligne.
/// Claude écrit du Markdown ; la page le met en forme (marked), dessine les blocs ```mermaid (mermaid)
/// et ```graphique (chart.js, seulement quand la note en contient). Pas de transcription : la note est une synthèse.
/// Chaque section `##` est aussi une slide : bouton « Présenter », ou adresse terminée par `#slides`.
public enum RenduNote {
    /// À augmenter à chaque changement de mise en page : les notes existantes sont refaites au lancement.
    public static let version = 4

    /// La page d'une note faite avec une ancienne mise en page est refaite depuis `synthese.md` (sans Claude).
    @discardableResult
    public static func mettreAJour(_ n: DossierNote, dossierWeb: URL) throws -> Bool {
        let page = n.url.appendingPathComponent(DossierNote.pageHTML)
        guard n.meta.etat == .fait,
              let md = try? String(contentsOf: n.url.appendingPathComponent(DossierNote.synthese), encoding: .utf8) else { return false }
        if let h = try? String(contentsOf: page, encoding: .utf8), h.contains("<meta name=\"version-rendu\" content=\"\(version)\">") { return false }
        try html(meta: n.meta, markdown: md, dossierWeb: dossierWeb).write(to: page, atomically: true, encoding: .utf8)
        return true
    }

    /// Premier titre `# …` de la synthèse, et le Markdown sans ce titre.
    public static func separerTitre(_ markdown: String) -> (titre: String?, corps: String) {
        var lignes = markdown.components(separatedBy: "\n")
        guard let i = lignes.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }),
              lignes[i].hasPrefix("# ") else { return (nil, markdown) }
        let titre = lignes[i].dropFirst(2).trimmingCharacters(in: .whitespaces)
        lignes.remove(at: i)
        return (titre.isEmpty ? nil : titre, lignes.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public static func dateLongue(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.dateFormat = "EEEE d MMMM yyyy 'à' HH:mm"
        return f.string(from: d)
    }

    public static func dureeLisible(_ t: TimeInterval) -> String {
        let m = Int((t / 60).rounded())
        if m < 1 { return "\(Int(t)) s" }
        return m < 60 ? "\(m) min" : "\(m / 60) h \(String(format: "%02d", m % 60))"
    }

    public static func html(meta: MetaNote, markdown: String, dossierWeb: URL) throws -> String {
        let (titreMd, corps) = separerTitre(markdown)
        let titre = (meta.titreManuel == true ? meta.titre : nil) ?? titreMd ?? meta.titre ?? "Réunion du \(dateLongue(meta.debut))"
        var details = [dateLongue(meta.debut).capitalizedPremiere, dureeLisible(meta.duree)]
        if meta.source == .appel { details.append("appel" + (meta.appli.map { " (\($0))" } ?? "")) }

        func lib(_ nom: String) throws -> String {
            try String(contentsOf: dossierWeb.appendingPathComponent(nom), encoding: .utf8)
                .replacingOccurrences(of: "</script", with: "<\\/script")
        }
        var scripts = [try lib("marked.min.js")]
        if corps.contains("```mermaid") { scripts.append(try lib("mermaid.min.js")) }
        if corps.contains("```graphique") { scripts.append(try lib("chart.min.js")) }

        return """
        <!DOCTYPE html>
        <html lang="fr">
        <head>
        <meta charset="utf-8">
        <meta name="version-rendu" content="\(version)">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data:; font-src data:">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(echapper(titre))</title>
        <style>\(css)</style>
        </head>
        <body>
        <main>
        <button id="presenter" type="button" title="Présenter en slides (←, →, Échap)">Présenter ▸</button>
        <header class="bloc"><h1>\(echapper(titre))</h1><p class="meta">\(details.map(echapper).joined(separator: " · "))</p></header>
        <article id="note"><pre class="brut">\(echapper(corps))</pre></article>
        <div id="compteur"></div>
        </main>
        <script id="markdown" type="application/json">\(try json(corps))</script>
        \(scripts.map { "<script>\($0)</script>" }.joined(separator: "\n"))
        <script>\(js)</script>
        </body>
        </html>
        """
    }

    static func json(_ s: String) throws -> String {
        let d = try JSONSerialization.data(withJSONObject: [s], options: [.withoutEscapingSlashes])
        // Tableau d'un élément : seule forme que JSONSerialization accepte ; « </ » neutralisé pour la balise script.
        return String(decoding: d, as: UTF8.self).replacingOccurrences(of: "</", with: "<\\/")
    }

    public static func echapper(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    static let css = """
    :root{color-scheme:light dark;--fond:#fbfaf8;--texte:#1d1d1f;--doux:#6e6e73;--trait:#e3e1dc;--accent:#b4232a;--carte:#fff}
    @media (prefers-color-scheme:dark){:root{--fond:#1c1c1e;--texte:#f2f2f7;--doux:#a1a1a6;--trait:#3a3a3c;--accent:#ff6961;--carte:#2c2c2e}}
    *{box-sizing:border-box}
    body{margin:0;background:var(--fond);color:var(--texte);font:16px/1.6 -apple-system,"SF Pro Text","Helvetica Neue",sans-serif;-webkit-font-smoothing:antialiased}
    main{max-width:760px;margin:0 auto;padding:48px 28px 80px}
    header{border-bottom:1px solid var(--trait);padding-bottom:18px;margin-bottom:8px}
    h1{font:700 30px/1.2 -apple-system,"SF Pro Display",sans-serif;letter-spacing:-.01em;margin:0 0 6px}
    .meta{color:var(--doux);margin:0;font-size:14px}
    h2{font-size:19px;margin:34px 0 10px;padding-top:4px}
    h3{font-size:16px;margin:22px 0 6px}
    ul,ol{padding-left:22px}li{margin:3px 0}
    table{border-collapse:collapse;width:100%;margin:12px 0;font-size:15px}
    th,td{text-align:left;padding:8px 10px;border-bottom:1px solid var(--trait);vertical-align:top}
    th{font-weight:600;color:var(--doux);font-size:13px;text-transform:none}
    blockquote{margin:12px 0;padding:2px 16px;border-left:3px solid var(--accent);color:var(--doux)}
    code{font:13px ui-monospace,Menlo,monospace}
    pre{background:var(--carte);border:1px solid var(--trait);border-radius:8px;padding:12px;overflow:auto}
    pre.brut{white-space:pre-wrap;font:15px/1.6 -apple-system,sans-serif;border:0;background:none;padding:0}
    .schema,.graphique{background:var(--carte);border:1px solid var(--trait);border-radius:10px;padding:16px;margin:14px 0;text-align:center;break-inside:avoid}
    .schema svg{max-width:100%;height:auto}
    .graphique{position:relative;height:340px}
    .rangee{display:flex;gap:14px;flex-wrap:wrap}.rangee>.graphique{flex:1 1 300px;margin:14px 0}
    #presenter{position:fixed;top:14px;right:14px;z-index:5;font:600 13px -apple-system,sans-serif;color:var(--texte);background:var(--carte);border:1px solid var(--trait);border-radius:8px;padding:7px 12px;cursor:pointer}
    #presenter:hover{border-color:var(--accent)}
    #compteur{display:none}
    body.slides{overflow:hidden}
    body.slides main{max-width:none;padding:0}
    body.slides #presenter{display:none}
    body.slides .bloc{display:none}
    body.slides .bloc.actif{display:flex;flex-direction:column;justify-content:center;height:100vh;width:100vw;padding:7vh 9vw;margin:0;border:0;overflow:hidden}
    body.slides header.bloc.actif{align-items:flex-start}
    body.slides header.bloc h1{font-size:2.6em}
    body.slides .bloc h2{font-size:1.7em;margin:0 0 .6em;color:var(--accent)}
    body.slides .schema,body.slides .graphique{flex:1 1 auto;min-height:0;display:flex;align-items:center;justify-content:center}
    body.slides .schema svg{max-height:62vh}
    body.slides .graphique{height:56vh;flex:0 0 auto;display:block}
    body.slides .rangee .graphique{height:48vh}
    body.slides #compteur{display:block;position:fixed;right:22px;bottom:16px;color:var(--doux);font:13px -apple-system,sans-serif}
    @media print{body{background:#fff;color:#000}main{padding:0}#presenter,#compteur{display:none}.bloc{break-inside:avoid-page}
      body.slides .bloc{display:block!important;height:auto;min-height:0;width:auto;break-after:page;break-inside:avoid;overflow:visible;padding:6px 20px;font-size:24px!important}
      body.slides #note>.bloc:last-child{break-after:auto}
      body.slides .bloc h2{margin-bottom:.4em}
      body.slides .schema svg{max-height:380px}body.slides .graphique,body.slides .rangee .graphique{height:250px;margin:8px 0}
      body.slides .bloc:has(> .graphique, > .rangee){display:grid!important;grid-template-columns:minmax(0,1fr) minmax(0,1fr);column-gap:28px;align-content:start}
      body.slides .bloc:has(> .graphique, > .rangee)>*{grid-column:1}
      body.slides .bloc:has(> .graphique, > .rangee)>h2{grid-column:1/-1}
      body.slides .bloc>.graphique,body.slides .bloc>.rangee{grid-column:2!important;grid-row:2/span 30;align-self:center;height:320px}
      body.slides .bloc>.rangee .graphique{height:150px}}
    """

    static let js = """
    (function(){
      var md = JSON.parse(document.getElementById('markdown').textContent)[0];
      var note = document.getElementById('note');
      var sombre = window.matchMedia && matchMedia('(prefers-color-scheme: dark)').matches;
      try {
        // Le HTML brut éventuel est affiché comme du texte : la note ne peut pas exécuter de code venu de la transcription.
        marked.use({ gfm: true, renderer: { html: function(t){ var d=document.createElement('div'); d.textContent=(t&&t.text)||t; return d.innerHTML; } } });
        note.innerHTML = marked.parse(md);
      } catch (e) { return; }
      // Chaque titre ## ouvre une section : une slide en mode présentation.
      var enfants = Array.prototype.slice.call(note.childNodes), courant = null;
      enfants.forEach(function(n){
        if (n.nodeType === 1 && n.tagName === 'H2') { courant = document.createElement('section'); courant.className = 'bloc'; note.appendChild(courant); }
        if (!courant) { courant = document.createElement('section'); courant.className = 'bloc'; note.appendChild(courant); }
        courant.appendChild(n);
      });
      var blocs = function(l){ return Array.prototype.slice.call(note.querySelectorAll('pre > code.language-' + l)); };
      var rendus = [];
      if (window.mermaid) {
        var noeuds = blocs('mermaid').map(function(c){
          var d = document.createElement('div'); d.className = 'schema mermaid'; d.textContent = c.textContent;
          d.dataset.source = c.textContent; c.parentNode.replaceWith(d); return d;
        });
        mermaid.initialize({ startOnLoad: false, securityLevel: 'strict', theme: sombre ? 'dark' : 'neutral', fontFamily: '-apple-system, sans-serif' });
        noeuds.forEach(function(d){
          rendus.push(mermaid.run({ nodes: [d] }).catch(function(){ var p = document.createElement('pre'); p.textContent = d.dataset.source; d.replaceWith(p); }));
        });
      }
      if (window.Chart) {
        var couleurs = ['#b4232a','#2a6fb0','#d98e04','#3a8f5c','#7b4bb5','#6e6e73'];
        Chart.defaults.color = sombre ? '#a1a1a6' : '#6e6e73';
        Chart.defaults.borderColor = sombre ? '#3a3a3c' : '#e3e1dc';
        blocs('graphique').forEach(function(c){
          try {
            var g = JSON.parse(c.textContent);
            var bloc = document.createElement('div'); bloc.className = 'graphique';
            var toile = document.createElement('canvas'); bloc.appendChild(toile); c.parentNode.replaceWith(bloc);
            var rond = g.type === 'pie' || g.type === 'doughnut';
            new Chart(toile, {
              type: g.type || 'bar',
              data: { labels: g.etiquettes || [], datasets: (g.series || []).map(function(s, i){
                return { label: s.nom, data: s.valeurs, borderColor: rond ? undefined : couleurs[i % 6],
                         backgroundColor: rond ? couleurs : couleurs[i % 6], borderWidth: 2, tension: .25 };
              }) },
              options: { responsive: true, maintainAspectRatio: false, animation: false,
                         plugins: { title: { display: !!g.titre, text: g.titre }, legend: { display: rond || (g.series || []).length > 1 } } }
            });
          } catch (e) {}
        });
      }
      var diapos = Array.prototype.slice.call(document.querySelectorAll('.bloc')), i = 0;
      var compteur = document.getElementById('compteur');
      function ajuster(d){ var t = 28; d.style.fontSize = t + 'px';
        while (t > 13 && d.scrollHeight > d.clientHeight + 2) { t -= 1; d.style.fontSize = t + 'px'; } }
      function montrer(n){ i = Math.max(0, Math.min(diapos.length - 1, n));
        diapos.forEach(function(d, k){ d.classList.toggle('actif', k === i); });
        compteur.textContent = (i + 1) + ' / ' + diapos.length; ajuster(diapos[i]);
        window.dispatchEvent(new Event('resize')); }
      function presenter(){ document.body.classList.add('slides'); montrer(0); }
      function quitter(){ document.body.classList.remove('slides');
        try { webkit.messageHandlers.presentation.postMessage(0); } catch (e) {} diapos.forEach(function(d){ d.classList.remove('actif'); d.style.fontSize = ''; });
        window.dispatchEvent(new Event('resize')); }
      window.presenter = presenter; window.quitterPresentation = quitter;
      document.getElementById('presenter').addEventListener('click', presenter);
      document.addEventListener('keydown', function(e){
        if (!document.body.classList.contains('slides')) return;
        if (['ArrowRight','ArrowDown','PageDown',' ','Enter'].indexOf(e.key) >= 0) { montrer(i + 1); e.preventDefault(); }
        else if (['ArrowLeft','ArrowUp','PageUp','Backspace'].indexOf(e.key) >= 0) { montrer(i - 1); e.preventDefault(); }
        else if (e.key === 'Home') montrer(0); else if (e.key === 'End') montrer(diapos.length - 1);
        else if (e.key === 'Escape') quitter();
      });
      document.addEventListener('click', function(e){
        if (!document.body.classList.contains('slides') || e.target.closest('a,button')) return;
        montrer(e.clientX > innerWidth / 3 ? i + 1 : i - 1);
      });
      // Deux graphiques qui se suivent : côte à côte (une seule slide lisible).
      Array.prototype.slice.call(note.querySelectorAll('.graphique + .graphique, .rangee + .graphique')).forEach(function(g){
        var a = g.previousElementSibling, r = a.classList.contains('rangee') ? a : (a.parentNode.classList.contains('rangee') ? a.parentNode : null);
        if (!r) { r = document.createElement('div'); r.className = 'rangee'; a.parentNode.insertBefore(r, a); r.appendChild(a); }
        r.appendChild(g);
      });
      // Les schémas se dessinent hors écran avant toute présentation (un bloc masqué donnerait un schéma vide).
      Promise.all(rendus).then(function(){ window.notePrete = true; if (location.hash === '#slides') presenter(); });
    })();
    """
}

extension String {
    var capitalizedPremiere: String { prefix(1).uppercased() + dropFirst() }
}
