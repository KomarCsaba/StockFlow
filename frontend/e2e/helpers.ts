import { expect, type Page } from "@playwright/test";

export const PASSWORD = "demo1234";
export const USERS = {
  admin: "admin@stockflow.local",
  staff: "munkatars@stockflow.local",
  viewer: "megtekinto@stockflow.local",
};

export async function login(page: Page, email: string, password = PASSWORD) {
  await page.goto("/login");
  await page.getByLabel("E-mail").fill(email);
  await page.getByLabel("Jelszó").fill(password);
  await page.getByRole("button", { name: "Belépés" }).click();
  await expect(page.getByRole("navigation", { name: "Fő navigáció" })).toBeVisible();
}

export async function logout(page: Page) {
  await page.getByRole("button", { name: "Felhasználói menü" }).click();
  await page.getByRole("menuitem", { name: "Kijelentkezés" }).click();
  await expect(page).toHaveURL(/\/login/);
}

/** Terméket választ a készlet- és rendelésablakokban használt gépelés közbeni keresőben. */
export async function pickProduct(page: Page, inputId: string, query: string) {
  await expect(page.getByRole("listbox")).toHaveCount(0); // ne legyen még bezáródó Select lista
  await page.locator(`#${inputId}`).fill(query);
  await page.getByRole("option", { name: new RegExp(query, "i") }).first().click();
}

export function toast(page: Page) {
  return page.locator("[data-sonner-toast]").last();
}
