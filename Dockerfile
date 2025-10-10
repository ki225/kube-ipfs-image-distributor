FROM node:18-alpine

WORKDIR /app

# 複製 package.json
COPY package*.json ./

# 安裝依賴（使用 npm install 而非 npm ci，因為沒有 package-lock.json）
RUN npm install --production --no-package-lock

# 複製應用代碼
COPY index.js ./

# 暴露端口
EXPOSE 3000

# 啟動應用
CMD ["node", "index.js"]