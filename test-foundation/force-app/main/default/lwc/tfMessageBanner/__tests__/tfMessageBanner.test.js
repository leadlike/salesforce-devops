import { createElement } from 'lwc';
import TfMessageBanner from 'c/tfMessageBanner';

const flushPromises = () => Promise.resolve();

function build(props = {}) {
    const element = createElement('c-tf-message-banner', { is: TfMessageBanner });
    Object.assign(element, props);
    document.body.appendChild(element);
    return element;
}

const q = (element, id) => element.shadowRoot.querySelector(`[data-id="${id}"]`);

describe('c-tf-message-banner', () => {
    afterEach(() => {
        while (document.body.firstChild) {
            document.body.removeChild(document.body.firstChild);
        }
    });

    it('renders the message with the info variant by default', async () => {
        const element = build({ message: 'Saved' });
        await flushPromises();

        expect(q(element, 'message').textContent).toBe('Saved');
        expect(q(element, 'banner').className).toContain('banner-info');
    });

    it('renders nothing when there is no message', async () => {
        const element = build({ message: '' });
        await flushPromises();

        expect(q(element, 'banner')).toBeNull();
    });

    it('applies a known variant', async () => {
        const element = build({ message: 'Oops', variant: 'error' });
        await flushPromises();

        expect(q(element, 'banner').className).toContain('banner-error');
    });

    it('falls back to info for an unknown variant', async () => {
        const element = build({ message: 'x', variant: 'purple' });
        await flushPromises();

        expect(q(element, 'banner').className).toContain('banner-info');
        expect(q(element, 'banner').className).not.toContain('purple');
    });

    it('shows the dismiss button only when dismissible', async () => {
        const fixed = build({ message: 'x' });
        const closable = build({ message: 'x', dismissible: true });
        await flushPromises();

        expect(q(fixed, 'dismiss')).toBeNull();
        expect(q(closable, 'dismiss')).not.toBeNull();
    });

    it('hides itself and fires a dismiss event carrying the message', async () => {
        const element = build({ message: 'Heads up', dismissible: true });
        const handler = jest.fn();
        element.addEventListener('dismiss', handler);
        await flushPromises();

        q(element, 'dismiss').click();
        await flushPromises();

        expect(handler).toHaveBeenCalledTimes(1);
        expect(handler.mock.calls[0][0].detail).toEqual({ message: 'Heads up' });
        expect(q(element, 'banner')).toBeNull();
    });

    it('uses a custom dismiss label', async () => {
        const element = build({ message: 'x', dismissible: true, dismissLabel: 'Close' });
        await flushPromises();

        expect(q(element, 'dismiss').textContent.trim()).toBe('Close');
    });
});
