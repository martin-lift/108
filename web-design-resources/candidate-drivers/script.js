"use strict";
const themeButton = document.getElementById("theme-button");
if (themeButton) themeButton.addEventListener("click", () => {
  const active = document.body.classList.toggle("dark");
  themeButton.setAttribute("aria-pressed", String(active));
  themeButton.textContent = active ? "Включи светла тема" : "Включи тъмна тема";
});
const infoButton = document.getElementById("info-button");
const infoPanel = document.getElementById("info-panel");
if (infoButton && infoPanel) infoButton.addEventListener("click", () => {
  infoPanel.hidden = !infoPanel.hidden;
  infoButton.setAttribute("aria-expanded", String(!infoPanel.hidden));
  infoButton.textContent = infoPanel.hidden ? "Покажи пояснението" : "Скрий пояснението";
});
const search = document.getElementById("resource-search");
if (search) search.addEventListener("input", () => {
  const query = search.value.trim().toLocaleLowerCase("bg");
  let count = 0;
  for (const item of document.querySelectorAll("#resources li")) {
    item.hidden = !item.textContent.toLocaleLowerCase("bg").includes(query);
    if (!item.hidden) count += 1;
  }
  document.getElementById("search-result").textContent = count ? `Показани материали: ${count}.` : "Няма намерени материали.";
});
const priceForm = document.getElementById("price-form");
if (priceForm) priceForm.addEventListener("submit", (event) => {
  event.preventDefault();
  const priceText = document.getElementById("price").value.trim();
  const discountText = document.getElementById("discount").value.trim();
  const price = Number(priceText), discount = Number(discountText);
  const result = document.getElementById("price-result");
  if (!priceText || !discountText || !Number.isFinite(price) || !Number.isFinite(discount) || price < 0 || discount < 0 || discount > 100) {
    result.textContent = "Въведете неотрицателна цена и отстъпка от 0 до 100%.";
    return;
  }
  result.textContent = `Учебна крайна цена: ${(price * (1 - discount / 100)).toFixed(2)}.`;
});
const contactForm = document.getElementById("contact-form");
if (contactForm) contactForm.addEventListener("submit", (event) => {
  event.preventDefault();
  document.getElementById("contact-result").textContent = "Локалната проверка е успешна. Запитването не е изпратено или записано.";
});
