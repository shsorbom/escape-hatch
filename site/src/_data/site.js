// Values come from .env via docker-compose build args.
export default {
  domain: process.env.DOMAIN || "example.org",
  name: process.env.COMMUNITY_NAME || "Our Community",
  contactEmail: process.env.CONTACT_EMAIL || "friends@example.org",
};
