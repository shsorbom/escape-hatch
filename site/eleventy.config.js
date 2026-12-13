// Eleventy: a tiny static-site generator. Pages live in src/, news posts in
// src/news/posts/*.md (just add a new markdown file to publish a post).
export default function (eleventyConfig) {
  eleventyConfig.addPassthroughCopy("src/css");

  // Newest first
  eleventyConfig.addCollection("news", (api) =>
    api.getFilteredByGlob("src/news/posts/*.md").sort((a, b) => b.date - a.date)
  );

  eleventyConfig.addFilter("niceDate", (d) =>
    new Date(d).toLocaleDateString("en-US", { year: "numeric", month: "long", day: "numeric", timeZone: "UTC" })
  );
  eleventyConfig.addFilter("isoDate", (d) => new Date(d).toISOString().slice(0, 10));
  eleventyConfig.addFilter("head", (arr, n) => (arr || []).slice(0, n));

  return {
    dir: { input: "src", includes: "_includes", output: "_site" },
    markdownTemplateEngine: "njk",
    htmlTemplateEngine: "njk",
  };
}
