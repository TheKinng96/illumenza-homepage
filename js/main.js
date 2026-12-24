// Homepage language switch. index.html sets html[lang] before first paint from
// the saved choice (or ?lang=); css/home.css shows the matching texts.
document.addEventListener('DOMContentLoaded', function() {
    const langToggle = document.getElementById('lang-toggle');
    const html = document.documentElement;

    const title = document.querySelector('title');
    const descriptions = document.querySelectorAll('meta[name="description"], meta[property="og:description"], meta[property="twitter:description"]');
    const titles = document.querySelectorAll('meta[property="og:title"], meta[property="twitter:title"]');

    // The Japanese texts are the ones written in the page itself.
    const japanese = {
        title: title.textContent,
        descriptions: Array.from(descriptions, el => el.content)
    };
    const english = {
        title: 'Illumenza - Smart Technology for Smarter Business Decisions',
        description: 'Illumenza creates intelligent solutions that help businesses capture, understand, and leverage customer insights for measurable results.'
    };

    function updatePageMeta() {
        const en = html.lang === 'en';
        title.textContent = en ? english.title : japanese.title;
        titles.forEach(el => { el.content = title.textContent; });
        descriptions.forEach((el, i) => { el.content = en ? english.description : japanese.descriptions[i]; });
    }

    langToggle.addEventListener('click', function() {
        html.lang = html.lang === 'en' ? 'ja' : 'en';
        try { localStorage.setItem('preferredLanguage', html.lang); } catch (e) { /* storage blocked */ }
        // A ?lang= left in the address would undo this choice on reload.
        const url = new URL(location.href);
        if (url.searchParams.has('lang')) {
            url.searchParams.delete('lang');
            history.replaceState(history.state, '', url);
        }
        updatePageMeta();
    });

    updatePageMeta();
});
