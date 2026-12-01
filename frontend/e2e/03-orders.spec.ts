import { expect, test, type Page } from "@playwright/test";

import { login, pickProduct, toast, USERS } from "./helpers";

async function freeStock(page: Page, sku: string): Promise<number> {
  await page.goto("/warehouses");
  const row = page.getByRole("row", { name: new RegExp(sku) });
  const cells = row.getByRole("cell");
  return Number((await cells.last().innerText()).replace(/\D/g, ""));
}

test("order lifecycle: refused confirmation, edit, reserve, fulfil", async ({ page }) => {
  await login(page, USERS.staff);
  const before = await freeStock(page, "KEY-002");

  await page.goto("/orders");
  await page.getByRole("button", { name: "Új rendelés" }).click();
  const dialog = page.getByRole("dialog");
  await dialog.locator("#order-customer").click();
  await page.getByRole("option", { name: "Tech Solutions Kft." }).click();
  await pickProduct(page, "order-line-0", "KEY-002");
  await dialog.getByLabel("Mennyiség").fill(String(before + 5));
  await dialog.getByRole("button", { name: "Mentés és visszaigazolás" }).click();

  // A szabad készletnél többet kérünk: piszkozatként mentődik, a visszaigazolás elutasul.
  await expect(toast(page)).toContainText(`kért: ${before + 5}, szabad: ${before}`);
  const sheet = page.getByRole("dialog");
  await expect(sheet.getByText("Piszkozat", { exact: true })).toBeVisible();
  const number = (await sheet.locator("h2").first().innerText()).trim();
  expect(number).toMatch(/^ORD-\d{4}-\d{3,}$/);

  await sheet.getByRole("button", { name: "Szerkesztés" }).click();
  const form = page.getByRole("dialog");
  await form.getByLabel("Mennyiség").fill("2");
  await form.getByRole("button", { name: "Mentés és visszaigazolás" }).click();
  await expect(toast(page)).toContainText("visszaigazolva");
  await expect(page.getByRole("dialog").getByText("2 db lefoglalva")).toBeVisible();

  expect(await freeStock(page, "KEY-002")).toBe(before - 2);

  await page.goto("/orders");
  await page.getByLabel("Rendelések keresése").fill(number);
  await page.getByRole("button", { name: number }).click();
  await page.getByRole("dialog").getByRole("button", { name: "Teljesítés (kiadás)" }).click();
  await page.getByRole("alertdialog").getByRole("button", { name: "Teljesítés" }).click();
  await expect(toast(page)).toContainText(`${number} teljesítve`);
  await expect(page.getByRole("dialog").getByText("Teljesítve, készlet kiadva")).toBeVisible();

  // A foglalt mennyiségből kiadás lett: a szabad készlet a kiinduló érték - 2 marad.
  expect(await freeStock(page, "KEY-002")).toBe(before - 2);
  await page.goto("/stock-movements");
  await expect(page.getByRole("row", { name: new RegExp(`Rendelés teljesítése: ${number}`) })).toBeVisible();
});
