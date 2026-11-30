import { LightningElement, api } from 'lwc';

const VARIANTS = ['info', 'success', 'warning', 'error'];

/**
 * Minimal, isolated reference component used to demonstrate and verify the Jest setup.
 * It touches no Apex, no data and no business automation.
 */
export default class TfMessageBanner extends LightningElement {
    @api message = '';
    @api dismissible = false;
    @api dismissLabel = 'Dismiss';

    _variant = 'info';
    dismissed = false;

    @api
    get variant() {
        return this._variant;
    }
    set variant(value) {
        // Unknown values fall back to "info" instead of producing an undefined CSS class.
        this._variant = VARIANTS.includes(value) ? value : 'info';
    }

    get isVisible() {
        return !this.dismissed && Boolean(this.message);
    }

    get containerClass() {
        return `banner banner-${this._variant}`;
    }

    handleDismiss() {
        this.dismissed = true;
        this.dispatchEvent(new CustomEvent('dismiss', { detail: { message: this.message } }));
    }
}
