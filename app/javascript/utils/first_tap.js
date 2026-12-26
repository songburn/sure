import { application } from "controllers/application";
import DialogController from "controllers/DS/dialog_controller";
import PhoneEntryController from "controllers/phone_entry_controller";
import PhoneEntryLauncherController from "controllers/phone_entry_launcher_controller";
import TransactionFormController from "controllers/transaction_form_controller";

// What a tap on «+» needs comes together with Turbo. The other controllers are loaded one by one
// afterwards, which takes a while when the app has just been updated: Turbo took the tap, dimmed the
// button and fetched the window, and nothing was there yet to open it.
application.register("DS--dialog", DialogController);
application.register("phone-entry-launcher", PhoneEntryLauncherController);
application.register("phone-entry", PhoneEntryController);
application.register("transaction-form", TransactionFormController);

// A tap made before that was kept by layouts/_early_tap. The controllers connect first.
setTimeout(() => {
  const button = document.querySelector("a[data-early-tap][data-waiting]");
  button?.removeAttribute("data-waiting");
  button?.click();
});
