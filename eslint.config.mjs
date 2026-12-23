export default [
  {
    files: ["app/javascript/controllers/**/*.js"],
    rules: {
      // ESLint counts the declaration and closing brace alongside the eight body lines.
      "max-lines-per-function": ["error", { max: 10, skipBlankLines: true, skipComments: true }],
      "max-statements": ["error", 8],
      complexity: ["error", 7],
      "max-depth": ["error", 2]
    }
  }
]
