#include <QDir>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QProcess>
#include <QJsonDocument>
#include <QJsonArray>
#include <QTimer>
#include <QFile>
class Runner: public QObject {
 Q_OBJECT
 public:
 QProcess proc;
 QString src;
 QFile log;
 Runner(QString card):src(card){
   log.setFileName("/tmp/phoenix-"+QString::number(QCoreApplication::applicationPid())+".log");
   if(!log.open(QIODevice::NewOnly|QIODevice::WriteOnly)) qWarning("journal indisponible");
   connect(&proc,&QProcess::readyReadStandardOutput,this,&Runner::read);
   connect(&proc,&QProcess::finished,this,[this](int code,QProcess::ExitStatus){read();emit done(code);});
   connect(&proc,&QProcess::errorOccurred,this,[this](auto e){if(e==QProcess::FailedToStart)emit done(1);});
 }
 void read(){
  while(proc.canReadLine()){
    auto line=proc.readLine();log.write(line);log.flush();
    auto k=line.indexOf(' ');
    auto msg=QJsonDocument::fromJson("["+line.mid(k+1)+"]").array().at(0).toString();
    emit update(line.left(k).toInt(),msg);
  }
 }
 Q_INVOKABLE void start(QStringList keys,bool apply){
    if(proc.state()!=QProcess::NotRunning)return;
    proc.start("/usr/bin/python3",QStringList{"-I","-B",QDir(QCoreApplication::applicationDirPath()).filePath("engine.py"),src,apply?"apply":"dry"}+keys);
 }
 signals:
 void update(int n,QString message);
 void done(int code);
};
int main(int argc,char **argv){
 QGuiApplication app(argc,argv);
 if(argc<2)return 2;
 Runner r(QString::fromLocal8Bit(argv[1]));
 QQmlApplicationEngine engine;
 engine.rootContext()->setContextProperty("runner",&r);
 engine.rootContext()->setContextProperty("smoke",app.arguments().contains("--smoke"));
 engine.rootContext()->setContextProperty("logName",r.log.fileName());
 engine.load(QUrl::fromLocalFile(QDir(QCoreApplication::applicationDirPath()).filePath("Main.qml")));
 if(engine.rootObjects().empty())return 3;
 return app.exec();
}
#include "ui.moc"
