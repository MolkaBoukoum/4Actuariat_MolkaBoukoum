pipeline {
    agent any

    parameters {
        string(name: 'CPU_THRESHOLD', defaultValue: '80', description: 'Seuil CPU en pourcent pour declencher l alerte Prometheus')
    }

    triggers {
        githubPush()
    }

    environment {
        NG_CLI_ANALYTICS = 'false'
        DOCKER_USER = 'molkaboukoum'
        BACKEND_IMAGE = 'molkaboukoum/boukoummolka_4actuariat_gestionprojets_backend'
        FRONTEND_IMAGE = 'molkaboukoum/boukoummolka_4actuariat_gestionprojets_frontend'
    }

    stages {
        stage('Checkout') {
            steps {
                checkout scm
            }
        }

        stage('Build Backend') {
            steps {
                dir('backend') {
                    sh 'mvn -B clean package -DskipTests'
                }
            }
        }

        stage('Test Backend') {
            steps {
                dir('backend') {
                    sh 'mvn -B test'
                }
            }
            post {
                always {
                    junit allowEmptyResults: true, testResults: 'backend/target/surefire-reports/*.xml'
                }
            }
        }

        stage('SonarQube Analysis') {
            when {
                expression { sh(returnStatus: true, script: 'curl -sf http://localhost:9000/api/system/status | grep -q UP') == 0 }
            }
            steps {
                dir('backend') {
                    withSonarQubeEnv('SonarQube') {
                        sh 'mvn -B org.sonarsource.scanner.maven:sonar-maven-plugin:sonar -Dsonar.projectKey=devops-backend -Dsonar.projectName=devops-backend'
                    }
                }
            }
        }

        stage('Quality Gate') {
            when {
                expression { sh(returnStatus: true, script: 'curl -sf http://localhost:9000/api/system/status | grep -q UP') == 0 }
            }
            steps {
                timeout(time: 5, unit: 'MINUTES') {
                    waitForQualityGate abortPipeline: true
                }
            }
        }

        stage('Build Frontend') {
            steps {
                dir('frontend') {
                    sh 'npm install'
                    sh 'npm run build'
                }
            }
        }

        stage('Build Docker Images') {
            steps {
                sh 'docker build -t $BACKEND_IMAGE:$BUILD_NUMBER -t $BACKEND_IMAGE:latest backend'
                sh 'docker build -t $FRONTEND_IMAGE:$BUILD_NUMBER -t $FRONTEND_IMAGE:latest frontend'
            }
        }

        stage('Push DockerHub') {
            steps {
                withCredentials([usernamePassword(credentialsId: 'dockerhub-creds', usernameVariable: 'DH_USER', passwordVariable: 'DH_PASS')]) {
                    sh 'echo "$DH_PASS" | docker login -u "$DH_USER" --password-stdin'
                    sh 'docker push $BACKEND_IMAGE:$BUILD_NUMBER'
                    sh 'docker push $BACKEND_IMAGE:latest'
                    sh 'docker push $FRONTEND_IMAGE:$BUILD_NUMBER'
                    sh 'docker push $FRONTEND_IMAGE:latest'
                }
            }
            post {
                always {
                    sh 'docker logout || true'
                }
            }
        }

        stage('Deploy to Kubernetes') {
            steps {
                sh 'kubectl apply -f k8s/'
                sh 'kubectl set image deployment/backend backend=$BACKEND_IMAGE:$BUILD_NUMBER'
                sh 'kubectl set image deployment/frontend frontend=$FRONTEND_IMAGE:$BUILD_NUMBER'
                sh 'kubectl rollout status deployment/backend --timeout=600s'
                sh 'kubectl rollout status deployment/frontend --timeout=600s'
            }
        }

        stage('Configure CPU Alert') {
            steps {
                sh 'kubectl apply -f monitoring/grafana.yaml'
                sh 'bash monitoring/apply-alerting.sh "$CPU_THRESHOLD"'
            }
        }

        stage('Archive') {
            steps {
                archiveArtifacts artifacts: 'backend/target/*.jar', fingerprint: true
            }
        }
    }

    post {
        success { echo 'Pipeline termine avec succes' }
        failure { echo 'Pipeline en echec' }
    }
}
