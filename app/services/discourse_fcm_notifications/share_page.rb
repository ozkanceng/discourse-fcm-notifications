# frozen_string_literal: true

require 'erb'

module DiscourseFcmNotifications
  # The public page of a share link: one HTML text without scripts or files of
  # others. Every value is escaped here.
  module SharePage
    PLAY_URL = 'https://play.google.com/store/apps/details?id=com.sorumatik'
    APP_STORE_URL = 'https://apps.apple.com/tr/app/id1493017386'
    DESCRIPTION = 'Adım adım video çözümünü Sorumatik’te izle.'

    STYLE = <<~CSS
      :root{color-scheme:light dark;--bg:#fff;--soft:#fff4ec;--text:#1c1917;--muted:#57534e;--line:#e7e5e4;--brand:#c2410c;--on:#fff}
      @media(prefers-color-scheme:dark){:root{--bg:#171412;--soft:#26201c;--text:#fafaf9;--muted:#c4beb9;--line:#44403c;--brand:#fdba74;--on:#1c1917}}
      *{box-sizing:border-box}
      body{margin:0;background:var(--bg);color:var(--text);font:17px/1.55 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif}
      main{max-width:600px;margin:0 auto;padding:20px 16px 40px}
      .brand{margin:0 0 14px;font-weight:800;color:var(--brand)}
      .board{display:block;width:100%;height:auto;aspect-ratio:1200/630;border-radius:16px;border:1px solid var(--line);background:var(--soft)}
      h1{margin:20px 0 4px;font-size:24px;line-height:1.3;overflow-wrap:anywhere}
      .lead,.hint{margin:0;color:var(--muted)}
      ol{margin:20px 0 0;padding:0;list-style:none;counter-reset:step}
      li{counter-increment:step;margin:0 0 10px;padding:14px 16px;border-radius:14px;background:var(--soft);overflow-wrap:anywhere}
      li::before{content:counter(step) ". adım";display:block;font-size:14px;font-weight:700;color:var(--brand)}
      a{display:flex;align-items:center;justify-content:center;min-height:52px;padding:12px 16px;border-radius:14px;font-weight:700;text-align:center;text-decoration:none}
      a:focus-visible{outline:3px solid var(--text);outline-offset:3px}
      .open{margin:20px 0 24px;background:var(--brand);color:var(--on)}
      .stores{display:flex;flex-wrap:wrap;gap:10px;margin-top:12px}
      .stores a{flex:1 1 200px;border:1px solid var(--line);color:var(--text)}
    CSS

    module_function

    def render(title:, steps:, code:, url:, image_url:)
      title = h(title)
      items = steps.map { |step| "<li>#{h(step)}</li>" }.join
      document(title, <<~HEAD, <<~BODY)
        <meta name="description" content="#{DESCRIPTION}">
        <meta property="og:type" content="website">
        <meta property="og:site_name" content="Sorumatik">
        <meta property="og:locale" content="tr_TR">
        <meta property="og:title" content="#{title}">
        <meta property="og:description" content="#{DESCRIPTION}">
        <meta property="og:url" content="#{h(url)}">
        <meta property="og:image" content="#{h(image_url)}">
        <meta property="og:image:width" content="1200">
        <meta property="og:image:height" content="630">
        <meta name="twitter:card" content="summary_large_image">
      HEAD
        <img class="board" src="#{h(image_url)}" width="1200" height="630" alt="Video çözümden bir kare">
        <h1>#{title}</h1>
        <p class="lead">#{steps.empty? ? 'Adım adım video çözüm' : 'Çözümün ilk adımları burada, devamı videoda.'}</p>
        #{"<ol>#{items}</ol>" unless steps.empty?}
        <a class="open" href="sorumatik://v/#{h(code)}">Videoyu uygulamada izle</a>
        <p class="hint">Uygulama yüklü değilse önce indir, sonra bu bağlantıyı yeniden aç.</p>
        #{stores}
      BODY
    end

    def not_found
      document('Bu video artık yok', '', <<~BODY)
        <h1>Bu video artık yok</h1>
        <p class="lead">Bağlantı yanlış olabilir ya da soru silinmiş olabilir. Kendi sorunu Sorumatik’te sorabilirsin.</p>
        #{stores}
      BODY
    end

    def stores
      %(<div class="stores"><a href="#{PLAY_URL}">Google Play’den indir</a><a href="#{APP_STORE_URL}">App Store’dan indir</a></div>)
    end

    # [title] is escaped already.
    def document(title, head, body)
      <<~HTML
        <!DOCTYPE html>
        <html lang="tr">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <meta name="robots" content="noindex">
        <title>#{title} - Sorumatik</title>
        #{head}<style>#{STYLE}</style>
        </head>
        <body><main>
        <p class="brand">Sorumatik</p>
        #{body}</main></body>
        </html>
      HTML
    end

    def h(text)
      ERB::Util.html_escape(text.to_s)
    end
  end
end
