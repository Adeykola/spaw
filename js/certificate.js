/* The volunteer certificate (certificate.html): a volunteer types the email
   they volunteered with, and gets their certificate of appreciation with
   their name, its certificate ID and Dr Ajokesings' signature on it, made
   here in the browser. The name and ID come from Backend.forms
   (volunteer_certificate() in supabase/setup-8.sql, live). */
document.addEventListener("DOMContentLoaded", () => {
  const form = document.querySelector("[data-certificate-form]");
  const emailInput = document.querySelector("#certificate-email");
  const findButton = document.querySelector("[data-certificate-find]");
  const downloadButton = document.querySelector("[data-certificate-download]");
  const status = document.querySelector("[data-certificate-status]");
  const canvas = document.querySelector("[data-certificate-canvas]");
  const caption = document.querySelector("[data-certificate-caption]");
  if (!form || !emailInput || !canvas || !window.Backend) return;

  const context = canvas.getContext("2d");
  const INK = "#7a0b12";      // the certificate's deep red
  const ID_INK = "#2b2522";
  // Where things go, as a share of the artwork's width (x) and height (y).
  const SPOT = {
    name: { x: 0.581, y: 0.572, maxWidth: 0.6, size: 0.042 },
    signature: { x: 0.846, bottom: 0.9, width: 0.105 },
    id: { x: 0.208, y: 0.979, size: 0.0128 },
  };

  const template = new Image();
  const signature = new Image();
  let certificate = null;

  function loadImage(image, src) {
    return new Promise((resolve, reject) => {
      image.onload = () => resolve(image);
      image.onerror = () => reject(new Error("The certificate artwork could not be loaded."));
      image.src = src;
    });
  }

  // The signature is the Dr Ajokesings logo (without "Productions"), in the
  // certificate's red rather than its usual white.
  async function loadSignature() {
    const res = await fetch("assets/images/logo.svg");
    if (!res.ok) throw new Error("The signature could not be loaded.");
    const svg = (await res.text()).replace(/fill="#ffffff"/gi, `fill="${INK}"`);
    return loadImage(signature, URL.createObjectURL(new Blob([svg], { type: "image/svg+xml" })));
  }

  const ready = Promise.all([
    loadImage(template, "assets/images/spaw-volunteer-certificate.jpg?v=2"),
    loadSignature(),
    document.fonts ? Promise.all([
      document.fonts.load(`700 80px "Playfair Display"`),
      document.fonts.load(`700 30px Manrope`),
    ]).catch(() => null) : null,
  ]);

  function fit(text, weight, family, size, maxWidth) {
    let px = size;
    context.font = `${weight} ${px}px ${family}`;
    while (context.measureText(text).width > maxWidth && px > size * 0.45) {
      px -= 2;
      context.font = `${weight} ${px}px ${family}`;
    }
  }

  function draw() {
    const w = template.naturalWidth;
    const h = template.naturalHeight;
    canvas.width = w;
    canvas.height = h;
    context.drawImage(template, 0, 0, w, h);
    if (!certificate) return;

    const s = SPOT.signature;
    const sw = w * s.width;
    const sh = sw * (signature.naturalHeight / signature.naturalWidth);
    context.drawImage(signature, w * s.x - sw / 2, h * s.bottom - sh, sw, sh);

    context.textBaseline = "middle";
    context.textAlign = "center";
    context.fillStyle = INK;
    fit(certificate.name, 700, `"Playfair Display", Georgia, serif`, w * SPOT.name.size, w * SPOT.name.maxWidth);
    context.fillText(certificate.name, w * SPOT.name.x, h * SPOT.name.y);

    context.textBaseline = "alphabetic";
    context.textAlign = "left";
    context.fillStyle = ID_INK;
    context.font = `700 ${Math.round(w * SPOT.id.size)}px Manrope, Arial, sans-serif`;
    context.fillText(`Certificate ID: ${certificate.certificateId}`, w * SPOT.id.x, h * SPOT.id.y);
  }

  function filename() {
    const clean = certificate.name.normalize("NFKD").replace(/[^\w-]+/g, "-").replace(/^-|-$/g, "");
    return `SPAW-volunteer-certificate${clean ? `-${clean}` : ""}.png`;
  }

  function download() {
    canvas.toBlob((blob) => {
      if (!blob) { status.textContent = "The certificate could not be made. Please try again."; return; }
      const url = URL.createObjectURL(blob);
      const link = document.createElement("a");
      link.href = url;
      link.download = filename();
      document.body.append(link);
      link.click();
      link.remove();
      window.setTimeout(() => URL.revokeObjectURL(url), 4000);
      status.textContent = "Your certificate has been downloaded.";
    }, "image/png");
  }

  form.addEventListener("submit", async (event) => {
    event.preventDefault();
    const email = emailInput.value.trim();
    if (!window.Backend.isEmail(email)) {
      status.textContent = "Type the email address you volunteered with.";
      emailInput.focus();
      return;
    }
    findButton.disabled = true;
    status.textContent = "Finding your certificate…";
    try {
      const [found] = await Promise.all([window.Backend.forms.volunteerCertificate(email), ready]);
      if (!found) {
        certificate = null;
        downloadButton.hidden = true;
        draw();
        caption.textContent = "Your certificate will appear here.";
        status.textContent = "We couldn't find a volunteer with that email. Use the email you volunteered with, or contact the team.";
        return;
      }
      certificate = found;
      draw();
      downloadButton.hidden = false;
      caption.textContent = `${found.name} · ${found.certificateId}`;
      status.textContent = `Here's your certificate, ${found.name.split(" ")[0]}. Thank you for serving.`;
    } catch (error) {
      status.textContent = error.message || "Something went wrong. Please try again.";
    } finally {
      findButton.disabled = false;
    }
  });

  downloadButton.addEventListener("click", () => { if (certificate) download(); });

  ready.then(draw).catch((error) => { status.textContent = error.message; });
});
