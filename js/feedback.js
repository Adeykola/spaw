/* Testimonies (testimonies.html) and reviews (SPAW-Review.html): the links
   shared by email and SMS after an event. Each form checks itself, sends
   through api.submitTestimony / api.submitReview, and gives way to a
   thank-you. A link can fill in the name and email:
   /testimonies?name=Ada%20Obi&email=ada@example.com */
document.addEventListener("DOMContentLoaded", () => {
  const form = document.querySelector("[data-feedback-form]");
  if (!form || !window.api) return;
  const kind = form.dataset.feedbackForm;                    // "testimony" or "review"
  const banner = form.querySelector("[data-form-error]");
  const submitBtn = form.querySelector("button[type='submit']");
  const done = document.querySelector("[data-feedback-done]");
  const field = (name) => form.elements.namedItem(name);
  const choice = (name) => { const c = form.querySelector(`input[name="${name}"]:checked`); return c ? c.value : ""; };

  const phone = FormFields.render({ id: "phone", label: "Phone number", type: "phone", required: false, full: true }, { prefix: kind });
  form.querySelector("[data-feedback-phone]").replaceWith(phone.node);

  const params = new URLSearchParams(location.search);
  if (params.get("name")) field("fullName").value = params.get("name");
  if (params.get("email")) field("email").value = params.get("email");

  // The word beside the stars.
  const word = form.querySelector("[data-star-word]");
  if (word) {
    form.querySelectorAll("input[name='rating']").forEach((star) => star.addEventListener("change", () => {
      word.textContent = form.querySelector(`label[for="${star.id}"]`).title;
    }));
  }

  // A question's error goes once it's answered.
  form.addEventListener("change", (e) => {
    const box = e.target.closest(".field");
    const error = box && box.querySelector(".field-error");
    if (error) error.textContent = "";
  });

  const setError = (key, message) => {
    const e = form.querySelector(`[data-field-error="${key}"]`);
    if (e) e.textContent = message;
  };
  function validate() {
    form.querySelectorAll(".field-error").forEach((e) => { e.textContent = ""; });
    let valid = true;
    if (!field("fullName").value.trim()) { setError("fullName", "Enter your full name."); valid = false; }
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(field("email").value.trim())) { setError("email", "Enter a valid email address."); valid = false; }
    if (phone.check()) valid = false;
    if (kind === "testimony" && !field("testimony").value.trim()) { setError("testimony", "Tell us your testimony."); valid = false; }
    if (kind === "review") {
      if (!choice("rating")) { setError("rating", "Choose a rating from 1 to 5 stars."); valid = false; }
      if (!field("review").value.trim()) { setError("review", "Tell us about your experience."); valid = false; }
    }
    if (!choice("permission")) { setError("permission", "Choose one."); valid = false; }
    return valid;
  }

  function payload() {
    const common = {
      fullName: field("fullName").value.trim().replace(/\s+/g, " "),
      email: field("email").value.trim(),
      phone: phone.read(),
      event: field("event").value.trim(),
      permission: choice("permission"),
    };
    if (kind === "testimony") return { ...common, testimony: field("testimony").value.trim() };
    return { ...common, rating: Number(choice("rating")), review: field("review").value.trim(), improve: field("improve").value.trim(), recommend: choice("recommend") };
  }

  form.addEventListener("submit", async (e) => {
    e.preventDefault();
    banner.textContent = "";
    if (!validate()) {
      const first = form.querySelector(".field-error:not(:empty)");
      const box = first && first.closest(".field");
      const input = box && box.querySelector("input, select, textarea");
      if (input) input.focus();
      return;
    }
    submitBtn.disabled = true;
    const label = submitBtn.textContent;
    submitBtn.textContent = "Sending…";
    try {
      await (kind === "testimony" ? api.submitTestimony(payload()) : api.submitReview(payload()));
      form.hidden = true;
      done.hidden = false;
      done.focus();
      window.scrollTo({ top: 0, behavior: "smooth" });
    } catch (err) {
      banner.textContent = err.message || "Something went wrong sending this. Please try again.";
    } finally {
      submitBtn.disabled = false;
      submitBtn.textContent = label;
    }
  });

  // Another one: the same person, a fresh form.
  document.querySelector("[data-feedback-again]").addEventListener("click", () => {
    const keep = { fullName: field("fullName").value, email: field("email").value, event: field("event").value };
    form.reset();
    Object.entries(keep).forEach(([k, v]) => { field(k).value = v; });
    if (word) word.textContent = "";
    done.hidden = true;
    form.hidden = false;
    form.querySelector("textarea").focus();
  });
});
